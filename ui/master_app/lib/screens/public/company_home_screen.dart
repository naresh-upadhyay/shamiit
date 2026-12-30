import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:shamiit_core/config/app_config.dart';
import 'public_website_provider.dart';
import 'widgets/shamiit_3d_hero.dart';
import 'widgets/shamiit_design_tokens.dart';
import 'widgets/shamiit_product_art.dart';
import 'widgets/shamiit_public_scaffold.dart';

class CompanyHomeScreen extends ConsumerStatefulWidget {
  const CompanyHomeScreen({super.key});

  @override
  ConsumerState<CompanyHomeScreen> createState() => _CompanyHomeScreenState();
}

class _CompanyHomeScreenState extends ConsumerState<CompanyHomeScreen> {
  String _marketRegion = 'india';
  int? _openFaqIdx = 0;

  static const _serviceHighlights = [
    (
      Icons.code_rounded,
      'Custom Software',
      'Tailor-made, scalable and business-focused solutions.',
      Color(0xFF2563EB),
      Color(0xFFF0F9FF),
      '/solutions',
    ),
    (
      Icons.smartphone_rounded,
      'Web & Mobile Apps',
      'High-performance web and mobile applications for real users.',
      Color(0xFF0284C7),
      Color(0xFFEFF6FF),
      '/solutions',
    ),
    (
      Icons.auto_awesome_rounded,
      'AI Agents & Automation',
      'AI-powered workflows, agents and process automation.',
      Color(0xFF7C3AED),
      Color(0xFFFDF4FF),
      '/solutions',
    ),
    (
      Icons.layers_rounded,
      'ERP & CRM',
      'Integrate, manage and scale your business operations.',
      Color(0xFF0891B2),
      Color(0xFFF0FDFA),
      '/solutions',
    ),
    (
      Icons.cloud_done_rounded,
      'Cloud & DevOps',
      'Reliable, secure and cost-efficient cloud deployments.',
      Color(0xFF059669),
      Color(0xFFECFDF5),
      '/solutions',
    ),
    (
      Icons.draw_rounded,
      'UI/UX & Digital Growth',
      'User-centric design, better experiences and technical SEO.',
      Color(0xFF9333EA),
      Color(0xFFF5F3FF),
      '/solutions',
    ),
  ];

  static const _processSteps = [
    ('01', 'Discover', 'Clarify business goals, workflows and constraints.'),
    ('02', 'Analyze', 'Map domain entities, integrations and security boundaries.'),
    ('03', 'Design', 'Craft responsive interfaces and modular system schemas.'),
    ('04', 'Develop', 'Build cleanly across web, mobile, AI workflows, and cloud APIs.'),
    ('05', 'Validate', 'Automated regression, responsiveness and SEO audits.'),
    ('06', 'Deploy & Scale', 'Production rollout, TLS domains and monitoring.'),
  ];

  static const _pillars = [
    (
      Icons.track_changes_rounded,
      'Requirement-focused engineering.',
      'We build systems around real operational workflows rather than rigid templates.',
    ),
    (
      Icons.layers_rounded,
      'Proprietary product experience.',
      'Battle-tested expertise from operating our own SaaS products in production.',
    ),
    (
      Icons.groups_outlined,
      'Direct technical collaboration.',
      'Work directly with engineers and architects from discovery to launch.',
    ),
    (
      Icons.bar_chart_rounded,
      'Practical, scalable architecture.',
      'Multi-tenant data isolation, cloud-ready services and responsive multi-platform UI.',
    ),
  ];

  void _goClean(String rawHref) {
    if (!shamiitShouldHandleNormalTap()) return;
    var h = rawHref.trim();
    if (h.isEmpty) {
      context.go('/products');
      return;
    }
    h = AppConfig.toRelativeIfSameOrigin(h);
    if (!h.startsWith('/')) h = '/$h';
    if (h.length > 1 && h.endsWith('/')) h = h.substring(0, h.length - 1);
    context.go(h);
  }

  Widget _productThumb(String key) {
    final k = key.toLowerCase();
    if (k.contains('gym')) {
      return Image.asset('assets/images/product_meri_gym.jpg',
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => const ProductIllustrationArt(kind: 'erp'));
    }
    if (k.contains('coach')) {
      return Image.asset('assets/images/product_apni_coaching.jpg',
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => const ProductIllustrationArt(kind: 'erp'));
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
    return const ProductIllustrationArt(kind: 'erp');
  }

  Color _productBg(String key) {
    final k = key.toLowerCase();
    if (k.contains('gym')) return const Color(0xFFFFF1F2);
    if (k.contains('coach')) return const Color(0xFFF5F3FF);
    if (k.contains('kisan')) return const Color(0xFFECFDF5);
    if (k.contains('career')) return const Color(0xFFFFF7ED);
    return const Color(0xFFEFF6FF);
  }

  IconData _productIcon(String key) {
    final k = key.toLowerCase();
    if (k.contains('school') && !k.contains('erp')) return Icons.school_rounded;
    if (k.contains('gym')) return Icons.fitness_center_rounded;
    if (k.contains('coach')) return Icons.menu_book_rounded;
    if (k.contains('erp')) return Icons.layers_rounded;
    if (k.contains('kisan')) return Icons.eco_rounded;
    if (k.contains('career')) return Icons.work_outline_rounded;
    return Icons.apps_rounded;
  }

  Color _productAccent(String key) {
    final k = key.toLowerCase();
    if (k.contains('gym')) return const Color(0xFFEA580C);
    if (k.contains('coach')) return const Color(0xFF7C3AED);
    if (k.contains('kisan')) return const Color(0xFF16A34A);
    if (k.contains('career')) return const Color(0xFFD97706);
    return const Color(0xFF2563EB);
  }

  IconData _indIcon(String? icon) {
    switch ((icon ?? '').toLowerCase()) {
      case 'graduation':
      case 'school':
        return Icons.school_outlined;
      case 'heart':
      case 'clinic':
        return Icons.local_hospital_outlined;
      case 'leaf':
      case 'agri':
        return Icons.eco_outlined;
      case 'cart':
        return Icons.shopping_cart_outlined;
      case 'dumbbell':
      case 'fitness':
        return Icons.fitness_center_outlined;
      case 'rocket':
        return Icons.rocket_launch_outlined;
      case 'users':
      case 'hr':
        return Icons.groups_outlined;
      case 'gamepad':
        return Icons.sports_esports_outlined;
      default:
        return Icons.apartment_outlined;
    }
  }

  IconData _serviceIcon(String? iconName) {
    switch ((iconName ?? '').toLowerCase()) {
      case 'ai':
      case 'sparkles':
      case 'brain':
        return Icons.auto_awesome_rounded;
      case 'smartphone':
      case 'mobile':
        return Icons.smartphone_rounded;
      case 'layers':
      case 'erp':
        return Icons.layers_rounded;
      case 'cloud':
        return Icons.cloud_done_rounded;
      case 'draw':
      case 'design':
      case 'seo':
        return Icons.draw_rounded;
      default:
        return Icons.code_rounded;
    }
  }

  IconData _pillarIcon(String? iconName) {
    switch ((iconName ?? '').toLowerCase()) {
      case 'layers':
        return Icons.layers_rounded;
      case 'groups':
      case 'team':
        return Icons.groups_outlined;
      case 'chart':
      case 'scale':
        return Icons.bar_chart_rounded;
      default:
        return Icons.track_changes_rounded;
    }
  }

  List<(IconData, String, String, Color, Color, String)> _resolveServices(
      PublicWebsiteData data) {
    final dbFeatured =
        data.services.where((s) => s['is_featured'] == true).take(6).toList();
    if (dbFeatured.length >= 4) {
      const palette = [
        (Color(0xFF2563EB), Color(0xFFF0F9FF)),
        (Color(0xFF0284C7), Color(0xFFEFF6FF)),
        (Color(0xFF7C3AED), Color(0xFFFDF4FF)),
        (Color(0xFF0891B2), Color(0xFFF0FDFA)),
        (Color(0xFF059669), Color(0xFFECFDF5)),
        (Color(0xFF9333EA), Color(0xFFF5F3FF)),
      ];
      return List.generate(dbFeatured.length, (i) {
        final s = dbFeatured[i];
        final pal = palette[i % palette.length];
        return (
          _serviceIcon('${s['icon_name'] ?? ''}'),
          '${s['name'] ?? s['category_title'] ?? ''}',
          '${s['short_desc'] ?? ''}',
          pal.$1,
          pal.$2,
          '${s['target_href'] ?? '/solutions'}',
        );
      });
    }
    return _serviceHighlights;
  }

  List<(String, String, String)> _resolveProcessSteps(PublicWebsiteData data) {
    final raw = data.sectionsFor('home')['process_steps'];
    if (raw is List && raw.isNotEmpty) {
      final parsed = <(String, String, String)>[];
      for (var i = 0; i < raw.length; i++) {
        final m = raw[i];
        if (m is Map) {
          parsed.add((
            '${m['step'] ?? (i + 1).toString().padLeft(2, '0')}',
            '${m['title'] ?? ''}',
            '${m['desc'] ?? m['description'] ?? ''}',
          ));
        }
      }
      if (parsed.isNotEmpty) return parsed;
    }
    return _processSteps;
  }

  List<(IconData, String, String)> _resolvePillars(PublicWebsiteData data) {
    final raw = data.sectionsFor('home')['pillars'];
    if (raw is List && raw.isNotEmpty) {
      final parsed = <(IconData, String, String)>[];
      for (final m in raw) {
        if (m is Map) {
          parsed.add((
            _pillarIcon('${m['icon'] ?? m['icon_name'] ?? ''}'),
            '${m['title'] ?? ''}',
            '${m['desc'] ?? m['description'] ?? ''}',
          ));
        }
      }
      if (parsed.isNotEmpty) return parsed;
    }
    return _pillars;
  }

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(publicWebsiteProvider);
    final w = MediaQuery.sizeOf(context).width;
    final isWide = w >= 1020;

    final flagship =
        data.products.where((p) => '${p['tier'] ?? 'flagship'}' == 'flagship').take(6).toList();
    final pipeline =
        data.products.where((p) => '${p['tier'] ?? ''}' == 'pipeline').toList();
    final bannerCfg = data.bannerFor('home');
    final servicesList = _resolveServices(data);
    final stepsList = _resolveProcessSteps(data);
    final pillarsList = _resolvePillars(data);

    return ShamiitPublicScaffold(
      activeNav: 'home',
      pageKey: 'home',
      bannerTitle: '${bannerCfg?['title'] ?? 'Have a bold idea? '}',
      bannerHighlight: '${bannerCfg?['highlight'] ?? 'Let’s engineer it.'}',
      bannerSub:
          '${bannerCfg?['subtitle'] ?? 'From concept to scalable product, we turn your vision into real, high-impact digital solutions.'}',
      bannerButtonLabel: '${bannerCfg?['button_label'] ?? 'Start a Project'}',
      bannerButtonRoute: '${bannerCfg?['button_route'] ?? '/start-a-project'}',
      child: Column(
        children: [
          // 1. CINEMATIC 3D HERO + CAPABILITY STRIP
          Shamiit3DHeroSection(
            stats: data.stats,
            homePage: data.page('home'),
            onDiscussProject: () => _goClean('${data.page('home')['primary_cta_href'] ?? '/start-a-project'}'),
            onExploreProducts: () => _goClean('${data.page('home')['secondary_cta_href'] ?? '/products'}'),
            onCompanyLogin: () => context.go('/login'),
          ),

          // 2. PRODUCT ECOSYSTEM ("One innovation ecosystem. Multiple products.")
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
                      crossAxisAlignment: WrapCrossAlignment.end,
                      spacing: 20,
                      runSpacing: 12,
                      children: [
                        Wrap(
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 8,
                          children: [
                            Text(
                              data.sectionText('home', 'products_title', 'One innovation ecosystem.'),
                              style: ShamiitPalette.serif(
                                  fontSize: isWide ? 36 : 26,
                                  color: ShamiitPalette.ink),
                            ),
                            GradientText(
                              data.sectionText('home', 'products_highlight', 'Multiple products.'),
                              gradient: ShamiitPalette.textDarkGradient,
                              style: ShamiitPalette.serif(
                                  fontSize: isWide ? 36 : 26,
                                  fontStyle: FontStyle.italic),
                            ),
                          ],
                        ),
                        Wrap(
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 14,
                          runSpacing: 10,
                          children: [
                            ConstrainedBox(
                              constraints: BoxConstraints(
                                maxWidth: isWide ? 420 : (w - 40).clamp(200.0, 420.0),
                              ),
                              child: Text(
                                data.sectionText(
                                  'home',
                                  'products_subtitle',
                                  'Our product suite solves real-world needs across education, fitness, agriculture, careers and more — built with technology, at scale.',
                                ),
                                style: ShamiitPalette.sans(
                                    fontSize: 13.8, color: ShamiitPalette.inkMuted),
                              ),
                            ),
                            if (isWide)
                              ShamiitRouteLink(
                                route: '/shop',
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 16, vertical: 10),
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(
                                        color: ShamiitPalette.ink
                                            .withValues(alpha: 0.18)),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(Icons.storefront_outlined,
                                          size: 16, color: ShamiitPalette.ink),
                                      const SizedBox(width: 8),
                                      Text('Software Store',
                                          style: ShamiitPalette.sans(
                                              fontSize: 13.2,
                                              fontWeight: FontWeight.w600,
                                              color: ShamiitPalette.ink)),
                                    ],
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: 26),

                    LayoutBuilder(
                      builder: (context, constraints) {
                        final cols = constraints.maxWidth >= 1120
                            ? 6
                            : (constraints.maxWidth >= 780
                                ? 3
                                : (constraints.maxWidth >= 500 ? 2 : 1));
                        const gap = 14.0;
                        final cw = (constraints.maxWidth - gap * (cols - 1)) / cols;
                        return Wrap(
                          spacing: gap,
                          runSpacing: gap,
                          children: flagship.map((p) {
                            final key = '${p['product_key'] ?? ''}';
                            final accent = _productAccent(key);
                            final isStore = data.isProductPurchasable(p);
                            final extUrl = '${p['external_url'] ?? ''}'.trim();
                            return SizedBox(
                              width: cw,
                              child: ShamiitRouteLink(
                                route: '${p['href'] ?? '/products'}'.replaceAll(RegExp(r'/$'), '').isEmpty
                                    ? '/'
                                    : ('${p['href'] ?? '/products'}'.endsWith('/')
                                        ? '${p['href'] ?? '/products'}'.substring(0, '${p['href'] ?? '/products'}'.length - 1)
                                        : '${p['href'] ?? '/products'}'),
                                onTapOverride: () => _goClean('${p['href'] ?? '/products'}'),
                                child: Container(
                                  padding: const EdgeInsets.all(14),
                                  decoration: BoxDecoration(
                                    color: _productBg(key),
                                    borderRadius: BorderRadius.circular(18),
                                    border: Border.all(
                                        color: accent.withValues(alpha: 0.14)),
                                  ),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Align(
                                        alignment: Alignment.centerRight,
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 8, vertical: 2),
                                          decoration: BoxDecoration(
                                            color: Colors.white,
                                            borderRadius:
                                                BorderRadius.circular(99),
                                            border: Border.all(
                                                color: accent.withValues(alpha: 0.25)),
                                          ),
                                          child: Text(
                                            isStore
                                                ? 'Store License'
                                                : (extUrl.isNotEmpty
                                                    ? 'External Site ↗'
                                                    : 'Platform'),
                                            style: ShamiitPalette.sans(
                                                fontSize: 9.8,
                                                fontWeight: FontWeight.w800,
                                                color: accent),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(height: 6),
                                      Row(
                                        children: [
                                          Container(
                                            width: 32,
                                            height: 32,
                                            decoration: BoxDecoration(
                                              color: Colors.white,
                                              borderRadius:
                                                  BorderRadius.circular(9),
                                            ),
                                            child: Icon(_productIcon(key),
                                                color: accent, size: 18),
                                          ),
                                          const SizedBox(width: 8),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  '${p['name'] ?? ''}',
                                                  maxLines: 1,
                                                  overflow: TextOverflow.ellipsis,
                                                  style: ShamiitPalette.sans(
                                                      fontSize: 13.5,
                                                      fontWeight: FontWeight.w800,
                                                      color: ShamiitPalette.ink),
                                                ),
                                                Text(
                                                  '${p['category'] ?? ''}',
                                                  maxLines: 1,
                                                  overflow: TextOverflow.ellipsis,
                                                  style: ShamiitPalette.sans(
                                                      fontSize: 10.5,
                                                      fontWeight: FontWeight.w700,
                                                      color: accent),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 10),
                                      Text(
                                        '${p['short_desc'] ?? ''}',
                                        maxLines: 3,
                                        overflow: TextOverflow.ellipsis,
                                        style: ShamiitPalette.sans(
                                            fontSize: 12,
                                            color: ShamiitPalette.inkMuted,
                                            height: 1.45),
                                      ),
                                      const SizedBox(height: 10),
                                      ClipRRect(
                                        borderRadius: BorderRadius.circular(10),
                                        child: Container(
                                          height: 78,
                                          width: double.infinity,
                                          color: Colors.white,
                                          child: _productThumb(key),
                                        ),
                                      ),
                                      const SizedBox(height: 10),
                                      Row(
                                        mainAxisAlignment:
                                            MainAxisAlignment.spaceBetween,
                                        children: [
                                          Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Text(
                                                data.isProductPurchasable(p)
                                                    ? 'Buy / Explore'
                                                    : 'Explore',
                                                style: ShamiitPalette.sans(
                                                    fontSize: 12.2,
                                                    fontWeight: FontWeight.w700,
                                                    color: ShamiitPalette.violet),
                                              ),
                                              const SizedBox(width: 4),
                                              const Icon(Icons.arrow_forward_rounded,
                                                  size: 13,
                                                  color: ShamiitPalette.violet),
                                            ],
                                          ),
                                          if ('${p['external_url'] ?? ''}'.trim().isNotEmpty)
                                            InkWell(
                                              onTap: () {
                                                final u = Uri.tryParse('${p['external_url']}'.trim());
                                                if (u != null) {
                                                  launchUrl(u, mode: LaunchMode.externalApplication);
                                                }
                                              },
                                              child: Text(
                                                'Visit Site ↗',
                                                style: ShamiitPalette.sans(
                                                    fontSize: 11.2,
                                                    fontWeight: FontWeight.w800,
                                                    color: accent),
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

                    if (pipeline.isNotEmpty) ...[
                      const SizedBox(height: 22),
                      Center(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 18, vertical: 12),
                          decoration: BoxDecoration(
                            color: ShamiitPalette.softBg,
                            borderRadius: BorderRadius.circular(16),
                            border:
                                Border.all(color: ShamiitPalette.borderLight),
                          ),
                          child: Wrap(
                            spacing: 14,
                            runSpacing: 10,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            alignment: WrapAlignment.center,
                            children: [
                              Text(
                                'Also in our innovation pipeline:',
                                style: ShamiitPalette.sans(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: ShamiitPalette.inkMuted),
                              ),
                              ...pipeline.map((p) => ActionChip(
                                    backgroundColor: Colors.white,
                                    label: Text(
                                      '${p['name'] ?? ''} (${p['status'] ?? 'R&D'})',
                                      style: ShamiitPalette.sans(
                                          fontSize: 12.2,
                                          fontWeight: FontWeight.w700),
                                    ),
                                    onPressed: () => _goClean(
                                        '${p['href'] ?? '/products'}'),
                                  )),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),

          // 3. OUR SERVICES (6 Cards + Link to Full Catalogue)
          Container(
            width: double.infinity,
            color: ShamiitPalette.softBg,
            padding: EdgeInsets.symmetric(horizontal: isWide ? 40 : 18, vertical: 52),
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
                              Text(data.sectionText('home', 'services_title', 'Our Services'),
                                  style: ShamiitPalette.serif(
                                      fontSize: isWide ? 36 : 26,
                                      color: ShamiitPalette.ink)),
                              const SizedBox(height: 6),
                              Text(
                                data.sectionText(
                                  'home',
                                  'services_subtitle',
                                  'End-to-end technology services to design, build and scale your digital vision.',
                                ),
                                style: ShamiitPalette.sans(
                                    fontSize: 14,
                                    color: ShamiitPalette.inkMuted),
                              ),
                            ],
                          ),
                        ),
                        if (isWide)
                          ShamiitRouteLink(
                            route: '/solutions',
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 16, vertical: 10),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                    color: ShamiitPalette.ink
                                        .withValues(alpha: 0.18)),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.arrow_forward_rounded,
                                      size: 15, color: ShamiitPalette.ink),
                                  const SizedBox(width: 8),
                                  Text('View All Solutions',
                                      style: ShamiitPalette.sans(
                                          fontSize: 13.2,
                                          fontWeight: FontWeight.w600,
                                          color: ShamiitPalette.ink)),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 24),
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final cols = constraints.maxWidth >= 1120
                            ? 6
                            : (constraints.maxWidth >= 780
                                ? 3
                                : (constraints.maxWidth >= 500 ? 2 : 1));
                        const gap = 14.0;
                        final cw = (constraints.maxWidth - gap * (cols - 1)) / cols;
                        return Wrap(
                          spacing: gap,
                          runSpacing: gap,
                          children: servicesList
                              .map((s) => SizedBox(
                                    width: cw,
                                    child: ShamiitRouteLink(
                                      route: s.$6,
                                      onTapOverride: () => context.go(s.$6),
                                      child: Container(
                                        padding: const EdgeInsets.all(16),
                                        decoration: BoxDecoration(
                                          color: s.$5,
                                          borderRadius:
                                              BorderRadius.circular(16),
                                          border: Border.all(
                                              color: s.$4
                                                  .withValues(alpha: 0.14)),
                                        ),
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Container(
                                              width: 38,
                                              height: 38,
                                              decoration: BoxDecoration(
                                                color: Colors.white,
                                                borderRadius:
                                                    BorderRadius.circular(10),
                                              ),
                                              child: Icon(s.$1,
                                                  color: s.$4, size: 20),
                                            ),
                                            const SizedBox(height: 12),
                                            Text(s.$2,
                                                style: ShamiitPalette.sans(
                                                    fontSize: 14,
                                                    fontWeight: FontWeight.w800,
                                                    color: ShamiitPalette.ink)),
                                            const SizedBox(height: 6),
                                            Text(s.$3,
                                                style: ShamiitPalette.sans(
                                                    fontSize: 12.2,
                                                    color:
                                                        ShamiitPalette.inkMuted,
                                                    height: 1.45)),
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
          ),

          // 4. INDUSTRIES WE SERVE
          Container(
            width: double.infinity,
            color: Colors.white,
            padding: EdgeInsets.symmetric(horizontal: isWide ? 40 : 18, vertical: 52),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1320),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      data.sectionText('home', 'industries_eyebrow', 'INDUSTRIES WE SERVE'),
                      style: ShamiitPalette.sans(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1.5,
                          color: ShamiitPalette.violet),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 16,
                      runSpacing: 10,
                      children: [
                        Wrap(
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 8,
                          children: [
                            Text(data.sectionText('home', 'industries_title', 'Technology built for'),
                                style: ShamiitPalette.serif(
                                    fontSize: isWide ? 36 : 26,
                                    color: ShamiitPalette.ink)),
                            GradientText(data.sectionText('home', 'industries_highlight', 'every ambition.'),
                                gradient: ShamiitPalette.textDarkGradient,
                                style: ShamiitPalette.serif(
                                    fontSize: isWide ? 36 : 26,
                                    fontStyle: FontStyle.italic)),
                          ],
                        ),
                        ShamiitRouteLink(
                          route: '/industries',
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.arrow_forward_rounded,
                                  size: 16, color: ShamiitPalette.violet),
                              const SizedBox(width: 6),
                              Text('Explore All Industries',
                                  style: ShamiitPalette.sans(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w700,
                                      color: ShamiitPalette.violet)),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 24),
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final cols = constraints.maxWidth >= 1040
                            ? 3
                            : (constraints.maxWidth >= 640 ? 2 : 1);
                        const gap = 14.0;
                        final cw = (constraints.maxWidth - gap * (cols - 1)) / cols;
                        return Wrap(
                          spacing: gap,
                          runSpacing: gap,
                          children: data.industries.map((ind) {
                            return SizedBox(
                              width: cw,
                              child: ShamiitRouteLink(
                                route: '/industries',
                                onTapOverride: () => context.go('/industries'),
                                child: Container(
                                  padding: const EdgeInsets.all(18),
                                  decoration: BoxDecoration(
                                    color: ShamiitPalette.softBg,
                                    borderRadius: BorderRadius.circular(16),
                                    border: Border.all(
                                        color: ShamiitPalette.borderLight),
                                  ),
                                  child: Row(
                                    children: [
                                      Container(
                                        width: 40,
                                        height: 40,
                                        decoration: BoxDecoration(
                                          color: Colors.white,
                                          borderRadius:
                                              BorderRadius.circular(11),
                                        ),
                                        child: Icon(
                                            _indIcon('${ind['icon_name'] ?? ''}'),
                                            color: ShamiitPalette.violet,
                                            size: 20),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text('${ind['title'] ?? ''}',
                                                style: ShamiitPalette.sans(
                                                    fontSize: 14.5,
                                                    fontWeight: FontWeight.w800,
                                                    color: ShamiitPalette.ink)),
                                            const SizedBox(height: 3),
                                            Text('${ind['short_desc'] ?? ''}',
                                                maxLines: 2,
                                                overflow: TextOverflow.ellipsis,
                                                style: ShamiitPalette.sans(
                                                    fontSize: 12.2,
                                                    color:
                                                        ShamiitPalette.inkMuted)),
                                          ],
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
                  ],
                ),
              ),
            ),
          ),

          // 5. ENGINEERING PROCESS + WHY SHAMIIT
          Container(
            width: double.infinity,
            color: ShamiitPalette.softBg,
            padding: EdgeInsets.symmetric(horizontal: isWide ? 40 : 18, vertical: 52),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1320),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      data.sectionText('home', 'process_title', 'From your idea to a working solution.'),
                      style: ShamiitPalette.serif(
                          fontSize: isWide ? 34 : 25,
                          color: ShamiitPalette.ink),
                    ),
                    const SizedBox(height: 22),
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final cols = constraints.maxWidth >= 1080
                            ? 6
                            : (constraints.maxWidth >= 660 ? 3 : 2);
                        const gap = 12.0;
                        final cw = (constraints.maxWidth - gap * (cols - 1)) / cols;
                        return Wrap(
                          spacing: gap,
                          runSpacing: gap,
                          children: stepsList
                              .map((st) => SizedBox(
                                    width: cw,
                                    child: Container(
                                      padding: const EdgeInsets.all(16),
                                      decoration: BoxDecoration(
                                        color: Colors.white,
                                        borderRadius: BorderRadius.circular(16),
                                        border: Border.all(
                                            color: ShamiitPalette.borderLight),
                                      ),
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(st.$1,
                                              style: ShamiitPalette.sans(
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.w800,
                                                  color: ShamiitPalette.violet)),
                                          const SizedBox(height: 6),
                                          Text(st.$2,
                                              style: ShamiitPalette.sans(
                                                  fontSize: 15,
                                                  fontWeight: FontWeight.w800,
                                                  color: ShamiitPalette.ink)),
                                          const SizedBox(height: 6),
                                          Text(st.$3,
                                              style: ShamiitPalette.sans(
                                                  fontSize: 12.2,
                                                  color:
                                                      ShamiitPalette.inkMuted)),
                                        ],
                                      ),
                                    ),
                                  ))
                              .toList(),
                        );
                      },
                    ),

                    const SizedBox(height: 44),
                    Text(
                      data.sectionText('home', 'pillars_title', 'Engineering-led thinking. Business-focused solutions.'),
                      style: ShamiitPalette.serif(
                          fontSize: isWide ? 32 : 24,
                          color: ShamiitPalette.ink),
                    ),
                    const SizedBox(height: 20),
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final cols = constraints.maxWidth >= 1040
                            ? 4
                            : (constraints.maxWidth >= 620 ? 2 : 1);
                        const gap = 14.0;
                        final cw = (constraints.maxWidth - gap * (cols - 1)) / cols;
                        return Wrap(
                          spacing: gap,
                          runSpacing: gap,
                          children: pillarsList
                              .map((p) => SizedBox(
                                    width: cw,
                                    child: Container(
                                      padding: const EdgeInsets.all(18),
                                      decoration: BoxDecoration(
                                        color: Colors.white,
                                        borderRadius: BorderRadius.circular(16),
                                        border: Border.all(
                                            color: ShamiitPalette.borderLight),
                                      ),
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Icon(p.$1,
                                              color: ShamiitPalette.violet),
                                          const SizedBox(height: 10),
                                          Text(p.$2,
                                              style: ShamiitPalette.sans(
                                                  fontSize: 15,
                                                  fontWeight: FontWeight.w800,
                                                  color: ShamiitPalette.ink)),
                                          const SizedBox(height: 6),
                                          Text(p.$3,
                                              style: ShamiitPalette.sans(
                                                  fontSize: 12.8,
                                                  color:
                                                      ShamiitPalette.inkMuted)),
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
          ),

          // 6. PORTFOLIO + PARTNER PLANS + FAQ
          Container(
            width: double.infinity,
            color: Colors.white,
            padding: EdgeInsets.symmetric(horizontal: isWide ? 40 : 18, vertical: 52),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1320),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (data.portfolio.isNotEmpty) ...[
                      Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 14,
                        runSpacing: 10,
                        children: [
                          Text('Portfolio Highlights',
                              style: ShamiitPalette.serif(
                                  fontSize: isWide ? 34 : 25,
                                  color: ShamiitPalette.ink)),
                          ShamiitRouteLink(
                            route: '/portfolio',
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 16, vertical: 10),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                    color: ShamiitPalette.ink
                                        .withValues(alpha: 0.18)),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.arrow_forward_rounded,
                                      size: 15, color: ShamiitPalette.ink),
                                  const SizedBox(width: 8),
                                  Text('Explore Full Portfolio',
                                      style: ShamiitPalette.sans(
                                          fontSize: 13.2,
                                          fontWeight: FontWeight.w600,
                                          color: ShamiitPalette.ink)),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 20),
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final cols = constraints.maxWidth >= 1040
                              ? 3
                              : (constraints.maxWidth >= 620 ? 2 : 1);
                          const gap = 16.0;
                          final cw =
                              (constraints.maxWidth - gap * (cols - 1)) / cols;
                          return Wrap(
                            spacing: gap,
                            runSpacing: gap,
                            children: data.portfolio.take(3).map((item) {
                              return SizedBox(
                                width: cw,
                                child: ShamiitRouteLink(
                                  route: '/portfolio',
                                  onTapOverride: () => context.go('/portfolio'),
                                  child: Container(
                                    padding: const EdgeInsets.all(20),
                                    decoration: BoxDecoration(
                                      color: ShamiitPalette.softBg,
                                      borderRadius: BorderRadius.circular(18),
                                      border: Border.all(
                                          color: ShamiitPalette.borderLight),
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text('${item['category'] ?? 'Product'}',
                                            style: ShamiitPalette.sans(
                                                fontSize: 11.5,
                                                fontWeight: FontWeight.w700,
                                                color: ShamiitPalette.violet)),
                                        const SizedBox(height: 6),
                                        Text('${item['title'] ?? ''}',
                                            style: ShamiitPalette.sans(
                                                fontSize: 17,
                                                fontWeight: FontWeight.w800,
                                                color: ShamiitPalette.ink)),
                                        const SizedBox(height: 8),
                                        Text('${item['short_desc'] ?? ''}',
                                            maxLines: 3,
                                            overflow: TextOverflow.ellipsis,
                                            style: ShamiitPalette.sans(
                                                fontSize: 13,
                                                color: ShamiitPalette.inkMuted)),
                                        const SizedBox(height: 12),
                                        Text('View Case Study ->',
                                            style: ShamiitPalette.sans(
                                                fontSize: 12.8,
                                                fontWeight: FontWeight.w700,
                                                color: ShamiitPalette.violet)),
                                      ],
                                    ),
                                  ),
                                ),
                              );
                            }).toList(),
                          );
                        },
                      ),
                      const SizedBox(height: 48),
                    ],

                    if (data.plans.isNotEmpty) ...[
                      Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 16,
                        runSpacing: 12,
                        children: [
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('EduSHAMIIT Yearly Partner Licensing',
                                  style: ShamiitPalette.serif(
                                      fontSize: isWide ? 30 : 23,
                                      color: ShamiitPalette.ink)),
                              Text(
                                'Choose India or International market to view annual partnership discounts by student capacity.',
                                style: ShamiitPalette.sans(
                                    fontSize: 13.8,
                                    color: ShamiitPalette.inkMuted),
                              ),
                            ],
                          ),
                          Wrap(
                            spacing: 10,
                            runSpacing: 8,
                            children: [
                              SegmentedButton<String>(
                                style: ButtonStyle(
                                  padding: WidgetStateProperty.all(
                                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                                  ),
                                ),
                                segments: const [
                                  ButtonSegment(
                                    value: 'india',
                                    label: Text('India Plans', softWrap: false),
                                  ),
                                  ButtonSegment(
                                    value: 'international',
                                    label: Text('International Plans', softWrap: false),
                                  ),
                                ],
                                selected: {_marketRegion},
                                onSelectionChanged: (s) =>
                                    setState(() => _marketRegion = s.first),
                              ),
                            ],
                          ),
                        ],
                      ),
                      const SizedBox(height: 18),
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final visiblePlans = data.plans.where((p) {
                            final mr = '${p['market_region'] ?? 'all'}'.toLowerCase();
                            return mr == 'all' || mr == _marketRegion;
                          }).toList();
                          final cols = constraints.maxWidth >= 1000
                              ? visiblePlans.length.clamp(1, 3)
                              : (constraints.maxWidth >= 620 ? 2 : 1);
                          const gap = 16.0;
                          final cw =
                              (constraints.maxWidth - gap * (cols - 1)) / cols;
                          return Wrap(
                            spacing: gap,
                            runSpacing: gap,
                            children: visiblePlans.map((p) {
                              final rawDisc = _marketRegion == 'international'
                                  ? (p['international_discount_pct'] ??
                                      p['discount_percent'] ??
                                      0)
                                  : (p['india_discount_pct'] ??
                                      p['discount_percent'] ??
                                      0);
                              final discPct = (rawDisc is num) ? rawDisc.toDouble() : double.tryParse('$rawDisc') ?? 0;
                              final uCount = p['max_users'] ?? p['max_students'];
                              final isUnlim = p['is_unlimited_students'] == true;
                              final rawCap = '${p['capacity_label'] ?? ''}'.trim();
                              final capacityLabel = rawCap.isNotEmpty
                                  ? rawCap
                                  : (isUnlim
                                      ? 'Unlimited Users'
                                      : (uCount is num && uCount > 0 ? 'Up to $uCount Users' : ''));
                              final maxInst = p['max_institutes'];
                              final hasInst = maxInst is num && maxInst > 0;
                              final revRaw = p['revenue_share_pct'];
                              final hasRev = revRaw is num && revRaw > 0;
                              final offerText = '${p['offer_text'] ?? ''}'.trim();
                              final countryLabel = '${p['country_name'] ?? ''}'.trim();
                              final descText = '${p['description'] ?? ''}'.trim();
                              final metaParts = <String>[
                                if (capacityLabel.isNotEmpty) capacityLabel,
                                if (hasInst) 'Up to $maxInst Institutes',
                                if (hasRev) '$revRaw% Partner Rev Share',
                                if (countryLabel.isNotEmpty) countryLabel,
                                'Yearly Plan',
                              ];
                              return SizedBox(
                                width: cw,
                                child: Container(
                                  padding: const EdgeInsets.all(22),
                                  decoration: BoxDecoration(
                                    color: ShamiitPalette.softBg,
                                    borderRadius: BorderRadius.circular(18),
                                    border: Border.all(
                                        color: ShamiitPalette.borderLight),
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text('${p['name'] ?? ''}',
                                          style: ShamiitPalette.sans(
                                              fontSize: 17,
                                              fontWeight: FontWeight.w800,
                                              color: ShamiitPalette.ink)),
                                      const SizedBox(height: 8),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 12, vertical: 6),
                                        decoration: BoxDecoration(
                                          color: ShamiitPalette.violet
                                              .withValues(alpha: 0.1),
                                          borderRadius:
                                              BorderRadius.circular(10),
                                        ),
                                        child: Text(
                                          discPct > 0
                                              ? 'Save ${discPct.toStringAsFixed(0)}% on Yearly Plan'
                                              : (offerText.isNotEmpty
                                                  ? offerText
                                                  : 'Yearly Partner Offer'),
                                          style: ShamiitPalette.serif(
                                            fontSize: 20,
                                            color: ShamiitPalette.violet,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(height: 8),
                                      Text(
                                        metaParts.join(' • '),
                                        style: ShamiitPalette.sans(
                                            fontSize: 12.2,
                                            fontWeight: FontWeight.w700,
                                            color: ShamiitPalette.ink),
                                      ),
                                      if (descText.isNotEmpty) ...[
                                        const SizedBox(height: 6),
                                        Text(descText,
                                            style: ShamiitPalette.sans(
                                                fontSize: 13,
                                                color: ShamiitPalette.inkMuted)),
                                      ],
                                      const SizedBox(height: 14),
                                      ShamiitRouteLink(
                                        route: '/partner/onboarding/personal-details',
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 16, vertical: 10),
                                          decoration: BoxDecoration(
                                            borderRadius:
                                                BorderRadius.circular(10),
                                            border: Border.all(
                                                color: ShamiitPalette.violet
                                                    .withValues(alpha: 0.4)),
                                          ),
                                          child: Text('Start Onboarding ->',
                                              style: ShamiitPalette.sans(
                                                  fontSize: 13,
                                                  fontWeight: FontWeight.w700,
                                                  color:
                                                      ShamiitPalette.violet)),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            }).toList(),
                          );
                        },
                      ),
                      const SizedBox(height: 48),
                    ],

                    if (data.faqs.isNotEmpty) ...[
                      Text(data.sectionText('home', 'faqs_title', 'Frequently Asked Questions'),
                          style: ShamiitPalette.serif(
                              fontSize: isWide ? 32 : 24,
                              color: ShamiitPalette.ink)),
                      const SizedBox(height: 18),
                      ...List.generate(data.faqs.length, (idx) {
                        final f = data.faqs[idx];
                        final open = _openFaqIdx == idx;
                        return Container(
                          margin: const EdgeInsets.only(bottom: 10),
                          decoration: BoxDecoration(
                            color: ShamiitPalette.softBg,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: ShamiitPalette.borderLight),
                          ),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(14),
                            onTap: () =>
                                setState(() => _openFaqIdx = open ? null : idx),
                            child: Padding(
                              padding: const EdgeInsets.all(16),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text('${f['question'] ?? ''}',
                                            style: ShamiitPalette.sans(
                                                fontSize: 14.5,
                                                fontWeight: FontWeight.w700,
                                                color: ShamiitPalette.ink)),
                                      ),
                                      Icon(
                                        open
                                            ? Icons.remove_rounded
                                            : Icons.add_rounded,
                                        color: ShamiitPalette.violet,
                                      ),
                                    ],
                                  ),
                                  if (open) ...[
                                    const SizedBox(height: 8),
                                    Text('${f['answer'] ?? ''}',
                                        style: ShamiitPalette.sans(
                                            fontSize: 13.5,
                                            color: ShamiitPalette.inkMuted,
                                            height: 1.55)),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        );
                      }),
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
