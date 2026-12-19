import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'public_website_provider.dart';
import 'widgets/shamiit_design_tokens.dart';
import 'widgets/shamiit_product_art.dart';
import 'widgets/shamiit_public_scaffold.dart';

Color _productTint(String key) {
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
  if (k.contains('clinic')) return Icons.favorite_outline_rounded;
  if (k.contains('parth')) return Icons.psychology_outlined;
  if (k.contains('game')) return Icons.sports_esports_outlined;
  return Icons.apps_rounded;
}

Color _productAccent(String key) {
  final k = key.toLowerCase();
  if (k.contains('gym')) return const Color(0xFFEA580C);
  if (k.contains('coach')) return const Color(0xFF7C3AED);
  if (k.contains('kisan')) return const Color(0xFF16A34A);
  if (k.contains('career')) return const Color(0xFFD97706);
  if (k.contains('clinic')) return const Color(0xFFEC4899);
  if (k.contains('game')) return const Color(0xFF10B981);
  return const Color(0xFF2563EB);
}

Widget _productArt(String key) {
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

String _slugRoute(String href, String productKey) {
  var s = href.trim();
  if (s.isEmpty) return '/product/$productKey';
  if (!s.startsWith('/')) s = '/$s';
  if (s.length > 1 && s.endsWith('/')) s = s.substring(0, s.length - 1);
  return s;
}

// ---------------------------------------------------------------------------
// 1. PRODUCTS SCREEN (/products & legacy product landing routes)
// ---------------------------------------------------------------------------

class ProductsScreen extends ConsumerWidget {
  final String? productSlug;

  const ProductsScreen({super.key, this.productSlug});

  Map<String, dynamic>? _findFocusedProduct(List<Map<String, dynamic>> all) {
    if (productSlug == null || productSlug!.trim().isEmpty) return null;
    final target = productSlug!.toLowerCase().replaceAll('/', '');
    final aliasMap = {
      'school-erp': 'edushamiit-erp',
      'desktop-games': 'shamiit-games',
    };
    final normalized = aliasMap[target] ?? target;
    for (final p in all) {
      final pk = '${p['product_key'] ?? ''}'.toLowerCase();
      final href = '${p['href'] ?? ''}'.replaceAll('/', '').toLowerCase();
      if (pk == normalized || pk == target || href == target) return p;
    }
    return null;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(publicWebsiteProvider);
    final page = data.page('products');
    final w = MediaQuery.sizeOf(context).width;
    final isWide = w >= 1020;

    final focused = _findFocusedProduct(data.products);
    final flagship =
        data.products.where((p) => '${p['tier'] ?? 'flagship'}' == 'flagship').toList();
    final pipeline =
        data.products.where((p) => '${p['tier'] ?? ''}' == 'pipeline').toList();

    final title = focused != null ? '${focused['name'] ?? ''}' : '${page['hero_title'] ?? 'Our'}';
    final highlight = focused != null
        ? '${focused['category'] ?? ''}'
        : '${page['hero_highlight'] ?? 'Products'}';
    final subtitle = focused != null
        ? '${focused['full_desc'] ?? focused['short_desc'] ?? ''}'
        : '${page['hero_subtitle'] ?? 'Purpose-built digital products that solve real-world problems across education, fitness, agriculture, careers and more.'}';

    return ShamiitPublicScaffold(
      activeNav: 'products',
      bannerTitle: 'Want a custom product or ',
      bannerHighlight: 'industry solution?',
      bannerSub:
          'Deploy one of our flagship platforms for your organization or collaborate with SHAMIIT to engineer a tailored solution.',
      bannerButtonLabel: 'Discuss Your Idea',
      bannerButtonRoute: '/start-a-project',
      child: Column(
        children: [
          ShamiitInnerHero(
            breadcrumbs: focused != null
                ? [('Home', '/'), ('Products', '/products'), ('${focused['name'] ?? ''}', '/products')]
                : const [('Home', '/'), ('Products', '/products')],
            title: title,
            highlight: highlight,
            subtitle: subtitle,
            heroImageAsset: 'assets/images/hero_products_3d.jpg',
            primaryLabel: focused != null ? 'Request Product Demo' : '${page['primary_cta_label'] ?? 'Explore All Products'}',
            onPrimary: () => context.go(focused != null ? '/book-a-meeting' : '/portfolio'),
            secondaryLabel: focused != null ? 'All SHAMIIT Products' : '${page['secondary_cta_label'] ?? 'Start a Project'}',
            onSecondary: () => context.go(focused != null ? '/products' : '/start-a-project'),
            stripItems: const [
              (Icons.rocket_launch_outlined, 'Domain-Focused Products', 'Built for real, everyday operations.'),
              (Icons.layers_rounded, 'Scalable & Reliable', 'Cloud & multi-tenant foundations.'),
              (Icons.verified_user_outlined, 'Secure & Compliant', 'Data privacy and role-based access.'),
              (Icons.sync_rounded, 'Continuously Evolving', 'Regular updates and AI capabilities.'),
            ],
          ),

          if (focused != null)
            _FocusedProductDetail(product: focused, isWide: isWide),

          // Flagship Product Suite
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
                      spacing: 20,
                      runSpacing: 10,
                      children: [
                        Text(
                          focused != null ? 'Explore More SHAMIIT Products' : 'Our Product Suite',
                          style: ShamiitPalette.serif(
                              fontSize: isWide ? 36 : 26, color: ShamiitPalette.ink),
                        ),
                        Text(
                          'A growing ecosystem of industry-focused platforms, designed and built by SHAMIIT.',
                          style: ShamiitPalette.sans(
                              fontSize: 14, color: ShamiitPalette.inkMuted),
                        ),
                      ],
                    ),
                    const SizedBox(height: 28),
                    if (!data.loaded && data.products.isEmpty)
                      const Padding(
                        padding: EdgeInsets.all(32),
                        child: Center(child: CircularProgressIndicator()),
                      )
                    else
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final cols = constraints.maxWidth >= 1060
                              ? 3
                              : (constraints.maxWidth >= 660 ? 2 : 1);
                          const gap = 18.0;
                          final cw = (constraints.maxWidth - gap * (cols - 1)) / cols;
                          return Wrap(
                            spacing: gap,
                            runSpacing: gap,
                            children: flagship.map((p) {
                              final key = '${p['product_key'] ?? ''}';
                              final accent = _productAccent(key);
                              final status = '${p['status'] ?? 'Live'}';
                              final route = _slugRoute('${p['href'] ?? ''}', key);
                              return SizedBox(
                                width: cw,
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(18),
                                  onTap: () => context.go(route),
                                  child: Container(
                                    padding: const EdgeInsets.all(20),
                                    decoration: BoxDecoration(
                                      color: _productTint(key),
                                      borderRadius: BorderRadius.circular(18),
                                      border: Border.all(
                                          color: accent.withValues(alpha: 0.16)),
                                    ),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Container(
                                              width: 40,
                                              height: 40,
                                              decoration: BoxDecoration(
                                                color: Colors.white,
                                                borderRadius:
                                                    BorderRadius.circular(11),
                                              ),
                                              child: Icon(_productIcon(key),
                                                  color: accent, size: 22),
                                            ),
                                            const SizedBox(width: 10),
                                            Expanded(
                                              child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  Text(
                                                    '${p['name'] ?? ''}',
                                                    style: ShamiitPalette.sans(
                                                        fontSize: 16.5,
                                                        fontWeight:
                                                            FontWeight.w800,
                                                        color:
                                                            ShamiitPalette.ink),
                                                  ),
                                                  Text(
                                                    '${p['category'] ?? ''}',
                                                    style: ShamiitPalette.sans(
                                                        fontSize: 11.5,
                                                        fontWeight:
                                                            FontWeight.w700,
                                                        color: accent),
                                                  ),
                                                ],
                                              ),
                                            ),
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      horizontal: 9,
                                                      vertical: 4),
                                              decoration: BoxDecoration(
                                                color: Colors.white,
                                                borderRadius:
                                                    BorderRadius.circular(99),
                                              ),
                                              child: Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  Container(
                                                    width: 7,
                                                    height: 7,
                                                    decoration:
                                                        const BoxDecoration(
                                                      color: Color(0xFF16A34A),
                                                      shape: BoxShape.circle,
                                                    ),
                                                  ),
                                                  const SizedBox(width: 5),
                                                  Text(
                                                    status,
                                                    style: ShamiitPalette.sans(
                                                        fontSize: 11,
                                                        fontWeight:
                                                            FontWeight.w700,
                                                        color: const Color(
                                                            0xFF15803D)),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 12),
                                        Text(
                                          '${p['short_desc'] ?? ''}',
                                          style: ShamiitPalette.sans(
                                              fontSize: 13.2,
                                              color: ShamiitPalette.inkMuted,
                                              height: 1.5),
                                        ),
                                        const SizedBox(height: 14),
                                        ClipRRect(
                                          borderRadius:
                                              BorderRadius.circular(12),
                                          child: Container(
                                            height: 116,
                                            width: double.infinity,
                                            color: Colors.white,
                                            child: _productArt(key),
                                          ),
                                        ),
                                        const SizedBox(height: 14),
                                        Row(
                                          children: [
                                            Text(
                                              'Explore Product',
                                              style: ShamiitPalette.sans(
                                                  fontSize: 13,
                                                  fontWeight: FontWeight.w700,
                                                  color: ShamiitPalette.violet),
                                            ),
                                            const SizedBox(width: 4),
                                            const Icon(
                                                Icons.arrow_forward_rounded,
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

                    if (pipeline.isNotEmpty) ...[
                      const SizedBox(height: 44),
                      Wrap(
                        spacing: 14,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            'Innovation Pipeline',
                            style: ShamiitPalette.serif(
                                fontSize: isWide ? 28 : 22,
                                color: ShamiitPalette.ink),
                          ),
                          Text(
                            'Next-generation products and research initiatives from SHAMIIT (not yet commercially released).',
                            style: ShamiitPalette.sans(
                                fontSize: 13.5, color: ShamiitPalette.inkMuted),
                          ),
                        ],
                      ),
                      const SizedBox(height: 18),
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final cols = constraints.maxWidth >= 980
                              ? 3
                              : (constraints.maxWidth >= 620 ? 2 : 1);
                          const gap = 16.0;
                          final cw = (constraints.maxWidth - gap * (cols - 1)) / cols;
                          return Wrap(
                            spacing: gap,
                            runSpacing: gap,
                            children: pipeline.map((p) {
                              final key = '${p['product_key'] ?? ''}';
                              final route = _slugRoute('${p['href'] ?? ''}', key);
                              final accent = _productAccent(key);
                              return SizedBox(
                                width: cw,
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(16),
                                  onTap: () => context.go(route),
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
                                          width: 44,
                                          height: 44,
                                          decoration: BoxDecoration(
                                            color: Colors.white,
                                            borderRadius:
                                                BorderRadius.circular(12),
                                          ),
                                          child: Icon(_productIcon(key),
                                              color: accent),
                                        ),
                                        const SizedBox(width: 14),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Wrap(
                                                spacing: 8,
                                                crossAxisAlignment:
                                                    WrapCrossAlignment.center,
                                                children: [
                                                  Text(
                                                    '${p['name'] ?? ''}',
                                                    style: ShamiitPalette.sans(
                                                        fontSize: 15,
                                                        fontWeight:
                                                            FontWeight.w700,
                                                        color:
                                                            ShamiitPalette.ink),
                                                  ),
                                                  Container(
                                                    padding: const EdgeInsets
                                                        .symmetric(
                                                        horizontal: 8,
                                                        vertical: 2),
                                                    decoration: BoxDecoration(
                                                      color: Colors.white,
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                              99),
                                                      border: Border.all(
                                                          color: accent
                                                              .withValues(
                                                                  alpha: 0.3)),
                                                    ),
                                                    child: Text(
                                                      '${p['status'] ?? 'R&D'}',
                                                      style: ShamiitPalette.sans(
                                                          fontSize: 10.5,
                                                          fontWeight:
                                                              FontWeight.w700,
                                                          color: accent),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                              const SizedBox(height: 5),
                                              Text(
                                                '${p['short_desc'] ?? ''}',
                                                style: ShamiitPalette.sans(
                                                    fontSize: 12.5,
                                                    color: ShamiitPalette
                                                        .inkMuted),
                                              ),
                                            ],
                                          ),
                                        ),
                                        const Icon(Icons.arrow_forward_rounded,
                                            size: 16,
                                            color: ShamiitPalette.violet),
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

class _FocusedProductDetail extends StatelessWidget {
  final Map<String, dynamic> product;
  final bool isWide;

  const _FocusedProductDetail({required this.product, required this.isWide});

  @override
  Widget build(BuildContext context) {
    final key = '${product['product_key'] ?? ''}';
    final features =
        (product['features'] as List<dynamic>? ?? []).map((e) => '$e').toList();
    final related = (product['related_links'] as List<dynamic>? ?? []);
    return Container(
      width: double.infinity,
      color: ShamiitPalette.softBg,
      padding: EdgeInsets.symmetric(horizontal: isWide ? 40 : 18, vertical: 40),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1320),
          child: Container(
            padding: const EdgeInsets.all(28),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: ShamiitPalette.borderLight),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 5),
                      decoration: BoxDecoration(
                        color: ShamiitPalette.violet.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: Text(
                        'STATUS: ${product['status'] ?? 'Live'}',
                        style: ShamiitPalette.sans(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: ShamiitPalette.violet),
                      ),
                    ),
                    Text(
                      '${product['category'] ?? ''}',
                      style: ShamiitPalette.sans(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: ShamiitPalette.inkMuted),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Text(
                  '${product['full_desc'] ?? product['short_desc'] ?? ''}',
                  style: ShamiitPalette.sans(
                      fontSize: 15.5, color: ShamiitPalette.ink, height: 1.65),
                ),
                if (features.isNotEmpty) ...[
                  const SizedBox(height: 22),
                  Text('Core Platform Capabilities',
                      style: ShamiitPalette.sans(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: ShamiitPalette.ink)),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: features
                        .map((f) => Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 14, vertical: 8),
                              decoration: BoxDecoration(
                                color: ShamiitPalette.softBg,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                    color: ShamiitPalette.borderLight),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(Icons.check_circle_rounded,
                                      size: 16, color: ShamiitPalette.violet),
                                  const SizedBox(width: 8),
                                  Text(f,
                                      style: ShamiitPalette.sans(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w600)),
                                ],
                              ),
                            ))
                        .toList(),
                  ),
                ],
                if (related.isNotEmpty) ...[
                  const SizedBox(height: 20),
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    children: related.whereType<Map>().map((l) {
                      return OutlinedButton.icon(
                        onPressed: () {
                          var href = '${l['href'] ?? '/contact'}';
                          if (href.startsWith('https://shamiit.com')) {
                            href = href.replaceFirst('https://shamiit.com', '');
                          }
                          if (href.length > 1 && href.endsWith('/')) {
                            href = href.substring(0, href.length - 1);
                          }
                          context.go(href.startsWith('/') ? href : '/$href');
                        },
                        icon: const Icon(Icons.arrow_forward_rounded, size: 14),
                        label: Text('${l['label'] ?? 'Learn More'}'),
                      );
                    }).toList(),
                  ),
                ],
                if (key.contains('edushamiit')) ...[
                  const SizedBox(height: 18),
                  Wrap(
                    spacing: 12,
                    runSpacing: 10,
                    children: [
                      ShamiitGradientButton(
                        label: 'Become an EduSHAMIIT B2B Partner',
                        onPressed: () => context.go('/activate-partner'),
                      ),
                      OutlinedButton(
                        onPressed: () => context.go('/book-a-meeting'),
                        child: const Text('Schedule Institutional Walkthrough'),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 2. ABOUT US SCREEN (/about & /testimonial)
// ---------------------------------------------------------------------------

class AboutScreen extends ConsumerWidget {
  final bool highlightDifferentiators;

  const AboutScreen({super.key, this.highlightDifferentiators = false});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(publicWebsiteProvider);
    final page = data.page('about');
    final w = MediaQuery.sizeOf(context).width;
    final isWide = w >= 1020;

    final storyKey = GlobalKey();
    final pillars = [
      (
        Icons.code_rounded,
        'Custom Software',
        'End-to-end software engineering expertise for mission-critical apps.',
      ),
      (
        Icons.memory_rounded,
        'AI & Automation',
        'Intelligent workflow agents, RAG copilots and practical automation.',
      ),
      (
        Icons.layers_rounded,
        'Enterprise Platforms',
        'Integrated, multi-tenant, role-secured cloud systems.',
      ),
      (
        Icons.inventory_2_outlined,
        'Digital Products',
        'Our own live SaaS products built across real industries.',
      ),
      (
        Icons.groups_rounded,
        'Skilled Team',
        'A dedicated multidisciplinary software & product engineering team.',
      ),
      (
        Icons.bolt_rounded,
        'Continuous Innovation',
        'Research, build and ship dependable next-generation capabilities.',
      ),
    ];

    final diffCards = [
      (
        Icons.track_changes_rounded,
        'Requirement-Focused Engineering',
        'We listen, understand operational bottlenecks and build what truly fits your needs.',
      ),
      (
        Icons.layers_rounded,
        'Proprietary Product Experience',
        'Hands-on experience shipping and operating our own SaaS products in production.',
      ),
      (
        Icons.handshake_outlined,
        'Direct Technical Collaboration',
        'Work directly with our engineering builders at every milestone.',
      ),
      (
        Icons.bar_chart_rounded,
        'Practical, Scalable Architecture',
        'Systems designed for security, Core Web Vitals speed and long-term growth.',
      ),
    ];

    return ShamiitPublicScaffold(
      activeNav: 'about',
      bannerTitle: 'Let’s build what’s next ',
      bannerHighlight: 'together.',
      bannerSub:
          'Partner with Shami Innovation and Technologies LLP for dependable, scalable technology solutions.',
      bannerButtonLabel: 'Start a Project',
      bannerButtonRoute: '/start-a-project',
      child: Column(
        children: [
          ShamiitInnerHero(
            breadcrumbs: const [('Home', '/'), ('About Us', '/about')],
            title: '${page['hero_title'] ?? 'About'}',
            highlight: '${page['hero_highlight'] ?? 'SHAMIIT'}',
            subtitle:
                '${page['hero_subtitle'] ?? 'A technology company engineering intelligent software, scalable platforms and impactful digital products.'}',
            primaryLabel: '${page['primary_cta_label'] ?? 'Get to Know Us'}',
            onPrimary: () {
              final ctx = storyKey.currentContext;
              if (ctx != null) {
                Scrollable.ensureVisible(ctx,
                    duration: const Duration(milliseconds: 420));
              }
            },
            secondaryLabel: '${page['secondary_cta_label'] ?? 'Join Our Team'}',
            onSecondary: () => context.go('/careers'),
            heroImageAsset: 'assets/images/hero_about_3d.jpg',
            stripItems: const [
              (Icons.engineering_outlined, 'Engineering-Driven', 'Built by passionate builders and architects.'),
              (Icons.layers_rounded, 'Product-Focused', 'Own software solving real-world needs.'),
              (Icons.memory_rounded, 'Innovation-Led', 'AI, automation and clean cloud engineering.'),
              (Icons.verified_user_outlined, 'Trusted & Compliant', 'MCA Registered LLP | LLPIN: ABZ-3395'),
            ],
          ),

          // Story + Mission / Vision
          Container(
            key: storyKey,
            width: double.infinity,
            color: Colors.white,
            padding: EdgeInsets.symmetric(horizontal: isWide ? 40 : 18, vertical: 54),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1320),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (isWide)
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(flex: 4, child: _storyArt()),
                          const SizedBox(width: 28),
                          Expanded(flex: 5, child: _storyCopy()),
                          const SizedBox(width: 24),
                          Expanded(flex: 4, child: _missionVision()),
                        ],
                      )
                    else ...[
                      _storyArt(),
                      const SizedBox(height: 22),
                      _storyCopy(),
                      const SizedBox(height: 22),
                      _missionVision(),
                    ],
                    const SizedBox(height: 44),
                    Row(
                      children: [
                        Text('Our Core ',
                            style: ShamiitPalette.serif(
                                fontSize: isWide ? 32 : 24,
                                color: ShamiitPalette.ink)),
                        GradientText('Strengths',
                            gradient: ShamiitPalette.textDarkGradient,
                            style: ShamiitPalette.serif(
                                fontSize: isWide ? 32 : 24,
                                fontStyle: FontStyle.italic)),
                      ],
                    ),
                    const SizedBox(height: 20),
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final cols = constraints.maxWidth >= 1080
                            ? 3
                            : (constraints.maxWidth >= 620 ? 2 : 1);
                        const gap = 16.0;
                        final cw = (constraints.maxWidth - gap * (cols - 1)) / cols;
                        return Wrap(
                          spacing: gap,
                          runSpacing: gap,
                          children: pillars
                              .map((p) => SizedBox(
                                    width: cw,
                                    child: Container(
                                      padding: const EdgeInsets.all(18),
                                      decoration: BoxDecoration(
                                        color: ShamiitPalette.softBg,
                                        borderRadius: BorderRadius.circular(16),
                                        border: Border.all(
                                            color: ShamiitPalette.borderLight),
                                      ),
                                      child: Row(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Container(
                                            width: 40,
                                            height: 40,
                                            decoration: BoxDecoration(
                                              color: Colors.white,
                                              borderRadius:
                                                  BorderRadius.circular(11),
                                            ),
                                            child: Icon(p.$1,
                                                color: ShamiitPalette.violet,
                                                size: 20),
                                          ),
                                          const SizedBox(width: 12),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Text(p.$2,
                                                    style: ShamiitPalette.sans(
                                                        fontSize: 15,
                                                        fontWeight:
                                                            FontWeight.w700,
                                                        color: ShamiitPalette
                                                            .ink)),
                                                const SizedBox(height: 4),
                                                Text(p.$3,
                                                    style: ShamiitPalette.sans(
                                                        fontSize: 12.8,
                                                        color: ShamiitPalette
                                                            .inkMuted)),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ))
                              .toList(),
                        );
                      },
                    ),
                    const SizedBox(height: 44),
                    Row(
                      children: [
                        Text('What Makes Us ',
                            style: ShamiitPalette.serif(
                                fontSize: isWide ? 32 : 24,
                                color: ShamiitPalette.ink)),
                        GradientText('Different',
                            gradient: ShamiitPalette.textDarkGradient,
                            style: ShamiitPalette.serif(
                                fontSize: isWide ? 32 : 24,
                                fontStyle: FontStyle.italic)),
                      ],
                    ),
                    const SizedBox(height: 20),
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final cols = constraints.maxWidth >= 1040
                            ? 4
                            : (constraints.maxWidth >= 620 ? 2 : 1);
                        const gap = 16.0;
                        final cw = (constraints.maxWidth - gap * (cols - 1)) / cols;
                        return Wrap(
                          spacing: gap,
                          runSpacing: gap,
                          children: diffCards
                              .map((d) => SizedBox(
                                    width: cw,
                                    child: Container(
                                      padding: const EdgeInsets.all(20),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFF5F3FF),
                                        borderRadius: BorderRadius.circular(18),
                                        border: Border.all(
                                            color: ShamiitPalette.violet
                                                .withValues(alpha: 0.14)),
                                      ),
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Container(
                                            width: 44,
                                            height: 44,
                                            decoration: BoxDecoration(
                                              color: Colors.white,
                                              borderRadius:
                                                  BorderRadius.circular(12),
                                            ),
                                            child: Icon(d.$1,
                                                color: ShamiitPalette.violet),
                                          ),
                                          const SizedBox(height: 14),
                                          Text(d.$2,
                                              style: ShamiitPalette.sans(
                                                  fontSize: 15.5,
                                                  fontWeight: FontWeight.w700,
                                                  color: ShamiitPalette.ink)),
                                          const SizedBox(height: 8),
                                          Text(d.$3,
                                              style: ShamiitPalette.sans(
                                                  fontSize: 13,
                                                  color:
                                                      ShamiitPalette.inkMuted,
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
          ),
        ],
      ),
    );
  }

  Widget _storyArt() {
    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: Container(
        height: 270,
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            colors: [Color(0xFF0A102A), Color(0xFF171E45)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            Image.asset('assets/images/shamiit_building_3d.jpg',
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => Image.asset(
                      'assets/images/hero_ecosystem_3d.jpg',
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                    )),
            Container(
              alignment: Alignment.bottomLeft,
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    Colors.transparent,
                    const Color(0xFF080D22).withValues(alpha: 0.9),
                  ],
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('SHAMIIT',
                      style: ShamiitPalette.serif(
                          fontSize: 22, color: Colors.white)),
                  Text('LLPIN: ABZ-3395 • Greater Noida, Uttar Pradesh, India',
                      style: ShamiitPalette.sans(
                          fontSize: 12, color: const Color(0xFFCBD5E1))),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _storyCopy() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text('Our ',
                style:
                    ShamiitPalette.serif(fontSize: 30, color: ShamiitPalette.ink)),
            GradientText('Story',
                gradient: ShamiitPalette.textDarkGradient,
                style: ShamiitPalette.serif(
                    fontSize: 30, fontStyle: FontStyle.italic)),
          ],
        ),
        const SizedBox(height: 12),
        Text(
          'SHAMIIT — Shami Innovation and Technologies LLP — is an MCA-registered software engineering and digital innovation company (LLPIN: ABZ-3395) headquartered in Greater Noida, India.',
          style: ShamiitPalette.sans(
              fontSize: 14.5, color: ShamiitPalette.ink, height: 1.65),
        ),
        const SizedBox(height: 12),
        Text(
          'From educational ERP platforms to enterprise software, AI workflows and interactive experiences, we combine engineering discipline, domain insight and product thinking to solve real-world challenges and create long-term impact.',
          style: ShamiitPalette.sans(
              fontSize: 14.2, color: ShamiitPalette.inkMuted, height: 1.65),
        ),
      ],
    );
  }

  Widget _missionVision() {
    return Column(
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: const Color(0xFFF5F3FF),
            borderRadius: BorderRadius.circular(18),
            border:
                Border.all(color: ShamiitPalette.violet.withValues(alpha: 0.16)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.track_changes_rounded,
                      color: ShamiitPalette.violet),
                  const SizedBox(width: 10),
                  Text('Our Mission',
                      style: ShamiitPalette.sans(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: ShamiitPalette.ink)),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                'To build reliable, intelligent and accessible technology solutions that empower businesses, institutions and communities.',
                style: ShamiitPalette.sans(
                    fontSize: 13.5, color: ShamiitPalette.inkMuted, height: 1.55),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: const Color(0xFFEFF6FF),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: const Color(0xFF3B82F6).withValues(alpha: 0.18)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.visibility_outlined,
                      color: Color(0xFF0284C7)),
                  const SizedBox(width: 10),
                  Text('Our Vision',
                      style: ShamiitPalette.sans(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: ShamiitPalette.ink)),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                'To be a trusted global software & AI innovation company creating scalable, durable digital platforms for a better tomorrow.',
                style: ShamiitPalette.sans(
                    fontSize: 13.5, color: ShamiitPalette.inkMuted, height: 1.55),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// 3. LEGACY INFO / LEGAL / BLOG PAGES (/blog, /privacy-policy, /terms-of-service, ...)
// ---------------------------------------------------------------------------

class PublicInfoPageScreen extends StatelessWidget {
  final String pageKey;

  const PublicInfoPageScreen({super.key, required this.pageKey});

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    final isWide = w >= 980;
    final spec = _resolve(pageKey);

    return ShamiitPublicScaffold(
      activeNav: pageKey == 'blog' ? 'insights' : 'about',
      showCtaBanner: true,
      child: Column(
        children: [
          ShamiitInnerHero(
            breadcrumbs: [('Home', '/'), (spec.title, '/$pageKey')],
            title: spec.title,
            highlight: spec.highlight,
            subtitle: spec.subtitle,
            primaryLabel: 'Contact Us',
            onPrimary: () => context.go('/contact'),
            secondaryLabel: 'Explore Products',
            onSecondary: () => context.go('/products'),
            stripItems: const [
              (Icons.verified_user_outlined, 'Shami Innovation and Technologies LLP', 'LLPIN: ABZ-3395 • MCA Registered'),
              (Icons.location_on_outlined, 'Greater Noida, India', 'Uttar Pradesh, India'),
            ],
          ),
          Container(
            width: double.infinity,
            color: Colors.white,
            padding: EdgeInsets.symmetric(horizontal: isWide ? 40 : 18, vertical: 52),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 960),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: spec.sections
                      .map((s) => Padding(
                            padding: const EdgeInsets.only(bottom: 24),
                            child: Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(22),
                              decoration: BoxDecoration(
                                color: ShamiitPalette.softBg,
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(
                                    color: ShamiitPalette.borderLight),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(s.$1,
                                      style: ShamiitPalette.sans(
                                          fontSize: 17,
                                          fontWeight: FontWeight.w800,
                                          color: ShamiitPalette.ink)),
                                  const SizedBox(height: 8),
                                  Text(s.$2,
                                      style: ShamiitPalette.sans(
                                          fontSize: 14.2,
                                          color: ShamiitPalette.inkMuted,
                                          height: 1.65)),
                                ],
                              ),
                            ),
                          ))
                      .toList(),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  _InfoSpec _resolve(String key) {
    switch (key) {
      case 'blog':
        return const _InfoSpec(
          title: 'Engineering',
          highlight: 'Insights',
          subtitle:
              'Technical perspectives from Shami Innovation and Technologies LLP on software architecture, AI workflows and SaaS engineering.',
          sections: [
            (
              'Designing Multi-Tenant SaaS ERP Systems with PostgreSQL RLS',
              'How EduSHAMIIT ERP isolates institutional tenants cleanly at the database layer using PostgreSQL Row Level Security and structured FastAPI service boundaries.'
            ),
            (
              'Practical AI Agents for Institutional & Enterprise Operations',
              'Lessons from integrating retrieval-augmented workflows and human-handover live concierge systems into real software platforms.'
            ),
            (
              'Need Architecture Guidance for Your Upcoming Platform?',
              'Book a discovery session or submit your requirements through Start a Project to speak directly with our engineering team.'
            ),
          ],
        );
      case 'terms-of-service':
        return const _InfoSpec(
          title: 'Terms of',
          highlight: 'Service',
          subtitle:
              'Terms governing access to Shami Innovation and Technologies LLP (SHAMIIT) public digital properties and enterprise software agreements.',
          sections: [
            (
              '1. Company Identity & Acceptance',
              'This website is operated by Shami Innovation and Technologies LLP (LLPIN: ABZ-3395), registered in Greater Noida, Uttar Pradesh, India. By accessing https://shamiit.com/ or submitting an enquiry, you agree to these terms.'
            ),
            (
              '2. Software Products & Custom Engagements',
              'Commercial use of EduSHAMIIT ERP, Apna School, Meri Gym, Apni Coaching, Kisan Mitra, Offcampuscareer, or custom engineering deliverables is governed by signed Master Service or SaaS Subscription Agreements.'
            ),
            (
              '3. Intellectual Property',
              'All SHAMIIT trademarks, platform architectures, codebases, designs and documentation remain the intellectual property of Shami Innovation and Technologies LLP unless explicitly transferred in writing.'
            ),
          ],
        );
      case 'refund-policy':
        return const _InfoSpec(
          title: 'Refund &',
          highlight: 'Cancellation Policy',
          subtitle:
              'Transparent milestone and SaaS subscription refund principles for SHAMIIT clients and B2B partners.',
          sections: [
            (
              'SaaS & Partner Licensing Subscriptions',
              'Subscription cancellations apply to upcoming billing cycles. Any statutory or billing dispute can be raised at info@shamiit.com with your transaction reference.'
            ),
            (
              'Custom Software Development Milestones',
              'Custom software projects follow milestone-based billing approved prior to execution. Completed and delivered milestones are non-refundable.'
            ),
          ],
        );
      case 'disclaimer':
        return const _InfoSpec(
          title: 'Legal',
          highlight: 'Disclaimer',
          subtitle:
              'Important disclosures regarding experimental R&D initiatives and product availability.',
          sections: [
            (
              'Product Availability vs. Innovation Pipeline',
              'Live commercial products are clearly labelled "Live". Research and pre-release initiatives such as Apna Clinic (In Development), Parth AI (R&D) and SHAMIIT Games are works in progress and not offered as generally available commercial software.'
            ),
            (
              'Contact Legal & Compliance',
              'Shami Innovation and Technologies LLP (LLPIN: ABZ-3395) — info@shamiit.com.'
            ),
          ],
        );
      default:
        return const _InfoSpec(
          title: 'Privacy',
          highlight: 'Policy',
          subtitle:
              'How Shami Innovation and Technologies LLP collects, processes and protects personal and enquiry data across SHAMIIT web & mobile apps.',
          sections: [
            (
              '1. Information We Collect',
              'We collect only the contact, project requirement, meeting scheduling or job application details you voluntarily submit via our forms, plus essential session telemetry required for platform security.'
            ),
            (
              '2. Data Storage & Protection',
              'Enquiry records, uploaded resumes and project specifications are stored securely in access-controlled PostgreSQL databases and encrypted storage buckets operated for Shami Innovation and Technologies LLP.'
            ),
            (
              '3. Your Rights & Contact',
              'To request correction or deletion of enquiry or candidate records, email info@shamiit.com referencing your submission details.'
            ),
          ],
        );
    }
  }
}

class _InfoSpec {
  final String title;
  final String highlight;
  final String subtitle;
  final List<(String, String)> sections;

  const _InfoSpec({
    required this.title,
    required this.highlight,
    required this.subtitle,
    required this.sections,
  });
}
