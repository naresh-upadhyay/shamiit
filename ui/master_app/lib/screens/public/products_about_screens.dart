import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:shamiit_core/shamiit_core.dart';

import 'public_website_provider.dart';
import 'widgets/shamiit_design_tokens.dart';
import 'widgets/shamiit_product_art.dart';
import 'widgets/shamiit_public_scaffold.dart';

String _formatPriceInr(num amount) => NumberFormat.currency(
      locale: 'en_IN',
      symbol: '₹',
      decimalDigits: 0,
    ).format(amount.round());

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

  Map<String, dynamic>? _findFocusedProduct(PublicWebsiteData data) {
    final all = data.products;
    if (productSlug == null || productSlug!.trim().isEmpty) return null;
    final target = productSlug!.toLowerCase().replaceAll('/', '');
    final aliasMap = {
      'school-erp': 'edushamiit-erp',
      'desktop-games': 'shamiit-games',
      'kisan-mitra-moat': 'kisan-mitra',
      'apni-coaching-product-key': 'apni-coaching',
      'apni-coaching-product-key-2': 'apni-coaching',
      'meri-gym-national-product-key': 'meri-gym',
      'meri-gym-global-activation-key': 'meri-gym',
      'apna-school-lifetime-license-activation-key-official-product': 'apna-school',
    };
    final shopMatch = data.shopItemBySlugOrSku(target);
    final normalized =
        '${shopMatch?['product_key'] ?? aliasMap[target] ?? target}'.toLowerCase();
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

    final focused = _findFocusedProduct(data);
    final focusedShopSlug = productSlug?.toLowerCase().replaceAll('/', '');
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
            _FocusedProductDetail(
              product: focused,
              isWide: isWide,
              highlightedSkuSlug: focusedShopSlug,
            ),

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
                                child: ShamiitRouteLink(
                                  route: route,
                                  onTapOverride: () => context.go(route),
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
                                child: ShamiitRouteLink(
                                  route: route,
                                  onTapOverride: () => context.go(route),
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

class _FocusedProductDetail extends ConsumerWidget {
  final Map<String, dynamic> product;
  final bool isWide;
  final String? highlightedSkuSlug;

  const _FocusedProductDetail({
    required this.product,
    required this.isWide,
    this.highlightedSkuSlug,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(publicWebsiteProvider);
    final cart = ref.watch(cartProvider);
    final key = '${product['product_key'] ?? ''}';
    final rawFeatures = (product['features'] as List<dynamic>? ?? []);
    final related = (product['related_links'] as List<dynamic>? ?? []);
    final skus = data.shopItemsForProduct(key);

    final heroVisual = ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: AspectRatio(
        aspectRatio: 16 / 10,
        child: _productArt(key),
      ),
    );

    final overviewBlock = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
              decoration: BoxDecoration(
                color: ShamiitPalette.violet.withValues(alpha: 0.12),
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
        const SizedBox(height: 14),
        Text(
          '${product['name'] ?? ''}',
          style: ShamiitPalette.serif(
              fontSize: isWide ? 36 : 26, color: ShamiitPalette.ink),
        ),
        const SizedBox(height: 12),
        Text(
          '${product['full_desc'] ?? product['short_desc'] ?? ''}',
          style: ShamiitPalette.sans(
              fontSize: 15.2, color: ShamiitPalette.ink, height: 1.68),
        ),
        const SizedBox(height: 18),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            ...related.whereType<Map>().map((l) {
              var href = '${l['href'] ?? '/contact'}';
              if (href.startsWith('https://shamiit.com')) {
                href = href.replaceFirst('https://shamiit.com', '');
              }
              if (href.length > 1 && href.endsWith('/')) {
                href = href.substring(0, href.length - 1);
              }
              final cleanHref = href.startsWith('/') ? href : '/$href';
              return ShamiitRouteLink(
                route: cleanHref,
                onTapOverride: () => context.go(cleanHref),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
                  decoration: BoxDecoration(
                    color: ShamiitPalette.softBg,
                    borderRadius: BorderRadius.circular(11),
                    border: Border.all(
                        color: ShamiitPalette.violet.withValues(alpha: 0.3)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('${l['label'] ?? 'Learn More'}',
                          style: ShamiitPalette.sans(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: ShamiitPalette.violet)),
                      const SizedBox(width: 6),
                      const Icon(Icons.arrow_forward_rounded,
                          size: 14, color: ShamiitPalette.violet),
                    ],
                  ),
                ),
              );
            }),
            if (key.contains('edushamiit'))
              ShamiitGradientButton(
                label: 'Become EduSHAMIIT Partner',
                route: '/activate-partner',
                onPressed: () => context.go('/activate-partner'),
              ),
          ],
        ),
      ],
    );

    return Container(
      width: double.infinity,
      color: ShamiitPalette.softBg,
      padding: EdgeInsets.symmetric(horizontal: isWide ? 40 : 18, vertical: 44),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1320),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: EdgeInsets.all(isWide ? 30 : 20),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: ShamiitPalette.borderLight),
                  boxShadow: [
                    BoxShadow(
                        color: ShamiitPalette.navy.withValues(alpha: 0.05),
                        blurRadius: 24,
                        offset: const Offset(0, 10)),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (isWide)
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(flex: 6, child: overviewBlock),
                          const SizedBox(width: 30),
                          Expanded(flex: 5, child: heroVisual),
                        ],
                      )
                    else ...[
                      heroVisual,
                      const SizedBox(height: 20),
                      overviewBlock,
                    ],
                    if (rawFeatures.isNotEmpty) ...[
                      const Divider(height: 44),
                      Text(
                        'Complete Modules & Architecture Highlights',
                        style: ShamiitPalette.serif(
                            fontSize: isWide ? 28 : 22,
                            color: ShamiitPalette.ink),
                      ),
                      const SizedBox(height: 18),
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final cols = constraints.maxWidth >= 980
                              ? 3
                              : (constraints.maxWidth >= 600 ? 2 : 1);
                          const gap = 14.0;
                          final cw = (constraints.maxWidth - gap * (cols - 1)) / cols;
                          return Wrap(
                            spacing: gap,
                            runSpacing: gap,
                            children: rawFeatures.map((item) {
                              String fTitle = '';
                              String fDesc = '';
                              if (item is Map) {
                                fTitle = '${item['title'] ?? ''}';
                                fDesc = '${item['desc'] ?? ''}';
                              } else {
                                fTitle = '$item';
                              }
                              return SizedBox(
                                width: cw,
                                child: Container(
                                  padding: const EdgeInsets.all(18),
                                  decoration: BoxDecoration(
                                    color: ShamiitPalette.softBg,
                                    borderRadius: BorderRadius.circular(16),
                                    border: Border.all(
                                        color: ShamiitPalette.borderLight),
                                  ),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          const Icon(Icons.check_circle_rounded,
                                              size: 18,
                                              color: ShamiitPalette.violet),
                                          const SizedBox(width: 8),
                                          Expanded(
                                            child: Text(fTitle,
                                                style: ShamiitPalette.sans(
                                                    fontSize: 14.5,
                                                    fontWeight: FontWeight.w800,
                                                    color: ShamiitPalette.ink)),
                                          ),
                                        ],
                                      ),
                                      if (fDesc.isNotEmpty) ...[
                                        const SizedBox(height: 8),
                                        Text(fDesc,
                                            style: ShamiitPalette.sans(
                                                fontSize: 13,
                                                color: ShamiitPalette.inkMuted,
                                                height: 1.5)),
                                      ],
                                    ],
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
              if (skus.isNotEmpty) ...[
                const SizedBox(height: 28),
                Container(
                  padding: EdgeInsets.all(isWide ? 28 : 20),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFF0E1430), Color(0xFF1A1442)],
                    ),
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(
                        color: ShamiitPalette.violet.withValues(alpha: 0.35)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 12,
                        runSpacing: 10,
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('OFFICIAL COMMERCIAL LICENSING',
                                  style: ShamiitPalette.sans(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: 1.3,
                                      color: ShamiitPalette.cyan)),
                              const SizedBox(height: 4),
                              Text('Order Lifetime License Key',
                                  style: ShamiitPalette.serif(
                                      fontSize: 26, color: Colors.white)),
                            ],
                          ),
                          if (cart.totalCount > 0)
                            ShamiitRouteLink(
                              route: '/cart',
                              onTapOverride: () => context.go('/cart'),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 14, vertical: 10),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(11),
                                ),
                                child: Text(
                                  'Go to Cart (${cart.totalCount})',
                                  style: ShamiitPalette.sans(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w800,
                                      color: ShamiitPalette.ink),
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 20),
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final cols = skus.length > 1 && constraints.maxWidth >= 820
                              ? 2
                              : 1;
                          const gap = 16.0;
                          final cw = (constraints.maxWidth - gap * (cols - 1)) / cols;
                          return Wrap(
                            spacing: gap,
                            runSpacing: gap,
                            children: skus.map((s) {
                              final sku = '${s['sku'] ?? ''}';
                              final slug = '${s['slug'] ?? ''}';
                              final isHl = highlightedSkuSlug == slug.toLowerCase();
                              final reg = (s['regular_price_inr'] as num?) ?? 0;
                              final sale = (s['sale_price_inr'] as num?) ?? 0;
                              final terms = (s['license_terms'] as List<dynamic>? ?? [])
                                  .map((e) => '$e')
                                  .toList();
                              return SizedBox(
                                width: cw,
                                child: Container(
                                  padding: const EdgeInsets.all(20),
                                  decoration: BoxDecoration(
                                    color: Colors.white.withValues(alpha: 0.06),
                                    borderRadius: BorderRadius.circular(18),
                                    border: Border.all(
                                        color: isHl
                                            ? ShamiitPalette.cyan
                                            : Colors.white.withValues(alpha: 0.16),
                                        width: isHl ? 2 : 1),
                                  ),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text('${s['badge_text'] ?? s['edition']}',
                                          style: ShamiitPalette.sans(
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w700,
                                              color: ShamiitPalette.cyan)),
                                      const SizedBox(height: 6),
                                      Text('${s['title'] ?? ''}',
                                          style: ShamiitPalette.sans(
                                              fontSize: 17,
                                              fontWeight: FontWeight.w800,
                                              color: Colors.white)),
                                      const SizedBox(height: 6),
                                      Text('${s['short_desc'] ?? ''}',
                                          style: ShamiitPalette.sans(
                                              fontSize: 13,
                                              color: Colors.white70,
                                              height: 1.5)),
                                      if (terms.isNotEmpty) ...[
                                        const SizedBox(height: 10),
                                        ...terms.take(3).map((t) => Padding(
                                              padding:
                                                  const EdgeInsets.only(bottom: 4),
                                              child: Row(
                                                children: [
                                                  const Icon(Icons.check_rounded,
                                                      size: 14,
                                                      color: ShamiitPalette.cyan),
                                                  const SizedBox(width: 6),
                                                  Expanded(
                                                    child: Text(t,
                                                        style: ShamiitPalette.sans(
                                                            fontSize: 12,
                                                            color: Colors.white70)),
                                                  ),
                                                ],
                                              ),
                                            )),
                                      ],
                                      const Divider(
                                          height: 24, color: Colors.white12),
                                      Wrap(
                                        spacing: 12,
                                        runSpacing: 10,
                                        crossAxisAlignment:
                                            WrapCrossAlignment.center,
                                        alignment: WrapAlignment.spaceBetween,
                                        children: [
                                          Row(
                                            mainAxisSize: MainAxisSize.min,
                                            crossAxisAlignment:
                                                CrossAxisAlignment.baseline,
                                            textBaseline: TextBaseline.alphabetic,
                                            children: [
                                              Text(_formatPriceInr(sale),
                                                  style: ShamiitPalette.sans(
                                                      fontSize: 24,
                                                      fontWeight: FontWeight.w800,
                                                      color: Colors.white)),
                                              if (reg > sale) ...[
                                                const SizedBox(width: 8),
                                                Text(_formatPriceInr(reg),
                                                    style: ShamiitPalette.sans(
                                                        fontSize: 13.5,
                                                        color: Colors.white54,
                                                        decoration: TextDecoration
                                                            .lineThrough)),
                                              ],
                                            ],
                                          ),
                                          Wrap(
                                            spacing: 8,
                                            runSpacing: 8,
                                            children: [
                                              ShamiitGradientButton(
                                                label: 'Add to Cart',
                                                icon: Icons
                                                    .add_shopping_cart_rounded,
                                                padding: const EdgeInsets.symmetric(
                                                    horizontal: 14, vertical: 10),
                                                fontSize: 12.5,
                                                onPressed: () async {
                                                  await ref
                                                      .read(cartProvider.notifier)
                                                      .addShopItem(s);
                                                  if (context.mounted) {
                                                    showMasterToast(context,
                                                        'Added $sku to Shopping Cart!');
                                                  }
                                                },
                                              ),
                                              OutlinedButton(
                                                onPressed: () async {
                                                  await ref
                                                      .read(cartProvider.notifier)
                                                      .addShopItem(s);
                                                  if (context.mounted) {
                                                    context.go('/cart');
                                                  }
                                                },
                                                style: OutlinedButton.styleFrom(
                                                  foregroundColor: Colors.white,
                                                  side: const BorderSide(
                                                      color: Colors.white30),
                                                ),
                                                child: const Text('Buy Now'),
                                              ),
                                            ],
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
              ],
            ],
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
                    if (data.testimonials.isNotEmpty) ...[
                      Row(
                        children: [
                          Text('Client & Partner ',
                              style: ShamiitPalette.serif(
                                  fontSize: isWide ? 32 : 24,
                                  color: ShamiitPalette.ink)),
                          GradientText('Testimonials',
                              gradient: ShamiitPalette.textDarkGradient,
                              style: ShamiitPalette.serif(
                                  fontSize: isWide ? 32 : 24,
                                  fontStyle: FontStyle.italic)),
                        ],
                      ),
                      const SizedBox(height: 16),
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
                            children: data.testimonials.map((t) {
                              return SizedBox(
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
                                      const Icon(Icons.format_quote_rounded,
                                          size: 28,
                                          color: ShamiitPalette.violet),
                                      const SizedBox(height: 8),
                                      Text(
                                        '"${t['quote'] ?? ''}"',
                                        style: ShamiitPalette.sans(
                                            fontSize: 13.5,
                                            color: ShamiitPalette.ink,
                                            height: 1.58),
                                      ),
                                      const SizedBox(height: 14),
                                      Text(
                                        '${t['author_name'] ?? ''}',
                                        style: ShamiitPalette.sans(
                                            fontSize: 14.5,
                                            fontWeight: FontWeight.w800,
                                            color: ShamiitPalette.ink),
                                      ),
                                      Text(
                                        '${t['author_role'] ?? ''}',
                                        style: ShamiitPalette.sans(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600,
                                            color: ShamiitPalette.violet),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            }).toList(),
                          );
                        },
                      ),
                      const SizedBox(height: 44),
                    ],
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
// 3. DB-POWERED BLOGS, FAQ & OFFICIAL LEGAL PAGES
// ---------------------------------------------------------------------------

class BlogListScreen extends ConsumerStatefulWidget {
  const BlogListScreen({super.key});

  @override
  ConsumerState<BlogListScreen> createState() => _BlogListScreenState();
}

class _BlogListScreenState extends ConsumerState<BlogListScreen> {
  String _cat = 'All';
  String _search = '';

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(publicWebsiteProvider);
    final w = MediaQuery.sizeOf(context).width;
    final isWide = w >= 1020;

    final categories = <String>{'All'};
    for (final b in data.blogs) {
      categories.add('${b['category'] ?? 'Engineering'}');
    }

    final filtered = data.blogs.where((b) {
      if (_cat != 'All' && '${b['category'] ?? ''}' != _cat) return false;
      if (_search.trim().isEmpty) return true;
      final q = _search.toLowerCase();
      return '${b['title'] ?? ''}'.toLowerCase().contains(q) ||
          '${b['excerpt'] ?? ''}'.toLowerCase().contains(q) ||
          '${b['category'] ?? ''}'.toLowerCase().contains(q);
    }).toList();

    return ShamiitPublicScaffold(
      activeNav: 'insights',
      bannerTitle: 'Exploring AI, ERP or ',
      bannerHighlight: 'Cloud Modernization?',
      bannerSub:
          'Collaborate directly with SHAMIIT architects on custom software, RAG agents, or institutional ERP deployments.',
      bannerButtonLabel: 'Start a Project',
      bannerButtonRoute: '/start-a-project',
      child: Column(
        children: [
          ShamiitInnerHero(
            breadcrumbs: const [('Home', '/'), ('Insights & Blogs', '/blog')],
            title: 'Engineering',
            highlight: 'Insights & Research',
            subtitle:
                'Technical papers, MSME architecture blueprints, AI ROI analyses, and product engineering stories from Shami Innovation and Technologies LLP.',
            primaryLabel: 'Explore Software Store',
            onPrimary: () => context.go('/shop'),
            secondaryLabel: 'All Products',
            onSecondary: () => context.go('/products'),
            heroImageAsset: 'assets/images/hero_solutions_3d.jpg',
            stripItems: const [
              (Icons.auto_awesome_rounded, 'AI & Agentic SDLC', 'Applied research on SME ROI & AgriTech.'),
              (Icons.school_outlined, 'EdTech & ERP Guides', 'Operational strategies for schools & institutes.'),
              (Icons.dns_outlined, 'Open-Source Backbones', 'Practical cloud stacks built under budget.'),
              (Icons.verified_user_outlined, 'Founder & Company Story', 'Inside Shami Innovation & Technologies LLP.'),
            ],
          ),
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
                      spacing: 12,
                      runSpacing: 12,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        SizedBox(
                          width: isWide ? 320 : double.infinity,
                          child: TextField(
                            onChanged: (v) => setState(() => _search = v),
                            decoration: InputDecoration(
                              hintText: 'Search articles & research...',
                              prefixIcon: const Icon(Icons.search_rounded, size: 18),
                              filled: true,
                              fillColor: ShamiitPalette.softBg,
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                                borderSide: const BorderSide(
                                    color: ShamiitPalette.borderLight),
                              ),
                            ),
                          ),
                        ),
                        ...categories.map((c) {
                          final act = _cat == c;
                          return ChoiceChip(
                            label: Text(c),
                            selected: act,
                            selectedColor: ShamiitPalette.violet,
                            backgroundColor: ShamiitPalette.softBg,
                            labelStyle: ShamiitPalette.sans(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: act ? Colors.white : ShamiitPalette.ink),
                            onSelected: (_) => setState(() => _cat = c),
                          );
                        }),
                      ],
                    ),
                    const SizedBox(height: 28),
                    if (!data.loaded && data.blogs.isEmpty)
                      const Padding(
                        padding: EdgeInsets.all(40),
                        child: Center(child: CircularProgressIndicator()),
                      )
                    else
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final cols = constraints.maxWidth >= 1040
                              ? 3
                              : (constraints.maxWidth >= 640 ? 2 : 1);
                          const gap = 18.0;
                          final cw = (constraints.maxWidth - gap * (cols - 1)) / cols;
                          return Wrap(
                            spacing: gap,
                            runSpacing: gap,
                            children: filtered.map((b) {
                              final slug = '${b['slug'] ?? ''}';
                              final route = '/blog/$slug';
                              return SizedBox(
                                width: cw,
                                child: ShamiitRouteLink(
                                  route: route,
                                  onTapOverride: () => context.go(route),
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
                                        Row(
                                          mainAxisAlignment:
                                              MainAxisAlignment.spaceBetween,
                                          children: [
                                            Container(
                                              padding: const EdgeInsets.symmetric(
                                                  horizontal: 10, vertical: 4),
                                              decoration: BoxDecoration(
                                                color: Colors.white,
                                                borderRadius:
                                                    BorderRadius.circular(99),
                                              ),
                                              child: Text(
                                                '${b['category'] ?? 'Insights'}',
                                                style: ShamiitPalette.sans(
                                                    fontSize: 11,
                                                    fontWeight: FontWeight.w700,
                                                    color: ShamiitPalette.violet),
                                              ),
                                            ),
                                            Text(
                                              '${b['read_time'] ?? '6 min read'}',
                                              style: ShamiitPalette.sans(
                                                  fontSize: 11.5,
                                                  color:
                                                      ShamiitPalette.inkMuted),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 14),
                                        Text(
                                          '${b['title'] ?? ''}',
                                          style: ShamiitPalette.sans(
                                              fontSize: 16.5,
                                              fontWeight: FontWeight.w800,
                                              color: ShamiitPalette.ink,
                                              height: 1.35),
                                        ),
                                        const SizedBox(height: 10),
                                        Text(
                                          '${b['excerpt'] ?? ''}',
                                          maxLines: 3,
                                          overflow: TextOverflow.ellipsis,
                                          style: ShamiitPalette.sans(
                                              fontSize: 13.2,
                                              color: ShamiitPalette.inkMuted,
                                              height: 1.55),
                                        ),
                                        const SizedBox(height: 16),
                                        Row(
                                          mainAxisAlignment:
                                              MainAxisAlignment.spaceBetween,
                                          children: [
                                            Text(
                                              'By ${b['author_name'] ?? 'SHAMIIT'}',
                                              style: ShamiitPalette.sans(
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.w600,
                                                  color:
                                                      ShamiitPalette.inkMuted),
                                            ),
                                            Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Text('Read Article',
                                                    style: ShamiitPalette.sans(
                                                        fontSize: 12.8,
                                                        fontWeight:
                                                            FontWeight.w700,
                                                        color: ShamiitPalette
                                                            .violet)),
                                                const SizedBox(width: 4),
                                                const Icon(
                                                    Icons.arrow_forward_rounded,
                                                    size: 14,
                                                    color:
                                                        ShamiitPalette.violet),
                                              ],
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
        ],
      ),
    );
  }
}

class BlogDetailScreen extends ConsumerWidget {
  final String slug;
  const BlogDetailScreen({super.key, required this.slug});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(publicWebsiteProvider);
    final w = MediaQuery.sizeOf(context).width;
    final isWide = w >= 980;
    final post = data.blogBySlug(slug);

    if (!data.loaded && post == null) {
      return const ShamiitPublicScaffold(
        activeNav: 'insights',
        child: Padding(
          padding: EdgeInsets.all(80),
          child: Center(child: CircularProgressIndicator()),
        ),
      );
    }

    if (post == null) {
      return const BlogListScreen();
    }

    final tags = (post['tags'] as List<dynamic>? ?? []).map((e) => '$e').toList();

    return ShamiitPublicScaffold(
      activeNav: 'insights',
      child: Column(
        children: [
          ShamiitInnerHero(
            breadcrumbs: [
              ('Home', '/'),
              ('Insights & Blogs', '/blog'),
              ('${post['category'] ?? 'Article'}', '/blog'),
            ],
            title: '${post['title'] ?? 'SHAMIIT Article'}',
            highlight: '',
            subtitle: '${post['excerpt'] ?? ''}',
            primaryLabel: 'Start a Project',
            onPrimary: () => context.go('/start-a-project'),
            secondaryLabel: 'All Articles',
            onSecondary: () => context.go('/blog'),
            heroImageAsset: 'assets/images/hero_solutions_3d.jpg',
            stripItems: [
              (Icons.person_outline_rounded, '${post['author_name'] ?? 'SHAMIIT Engineering'}', 'Author'),
              (Icons.calendar_today_outlined, '${post['published_label'] ?? '2026'}', 'Published'),
              (Icons.schedule_rounded, '${post['read_time'] ?? '6 min read'}', 'Reading Time'),
              (Icons.category_outlined, '${post['category'] ?? 'Engineering'}', 'Topic'),
            ],
          ),
          Container(
            width: double.infinity,
            color: Colors.white,
            padding: EdgeInsets.symmetric(horizontal: isWide ? 40 : 18, vertical: 54),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 940),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (tags.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 20),
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: tags
                              .map((t) => Chip(
                                    label: Text(t),
                                    backgroundColor: ShamiitPalette.softBg,
                                  ))
                              .toList(),
                        ),
                      ),
                    Container(
                      width: double.infinity,
                      padding: EdgeInsets.all(isWide ? 34 : 20),
                      decoration: BoxDecoration(
                        color: ShamiitPalette.softBg,
                        borderRadius: BorderRadius.circular(22),
                        border: Border.all(color: ShamiitPalette.borderLight),
                      ),
                      child: MarkdownBody(
                        data: '${post['content_md'] ?? post['excerpt'] ?? ''}',
                        selectable: false,
                        styleSheet: MarkdownStyleSheet(
                          h2: ShamiitPalette.serif(
                              fontSize: 25, color: ShamiitPalette.ink),
                          h3: ShamiitPalette.sans(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                              color: ShamiitPalette.ink),
                          p: ShamiitPalette.sans(
                              fontSize: 15,
                              color: ShamiitPalette.ink,
                              height: 1.72),
                          listBullet: ShamiitPalette.sans(
                              fontSize: 15,
                              color: ShamiitPalette.violet,
                              fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                    const SizedBox(height: 28),
                    ShamiitRouteLink(
                      route: '/blog',
                      onTapOverride: () => context.go('/blog'),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 18, vertical: 11),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(11),
                          border: Border.all(color: ShamiitPalette.borderLight),
                        ),
                        child: const Text('<- Back to All Insights & Blogs'),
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

class FaqPageScreen extends ConsumerWidget {
  const FaqPageScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(publicWebsiteProvider);
    final w = MediaQuery.sizeOf(context).width;
    final isWide = w >= 980;

    return ShamiitPublicScaffold(
      activeNav: 'faq',
      child: Column(
        children: [
          ShamiitInnerHero(
            breadcrumbs: const [('Home', '/'), ('FAQ', '/faq')],
            title: 'Frequently Asked',
            highlight: 'Questions',
            subtitle:
                'Answers on custom software source-code ownership, EduSHAMIIT ERP vs Apna School, 30-day trials, lifetime software licenses, AI solutions, and billing.',
            primaryLabel: 'Start a Project',
            onPrimary: () => context.go('/start-a-project'),
            secondaryLabel: 'Software Store',
            onSecondary: () => context.go('/shop'),
            stripItems: const [
              (Icons.verified_user_outlined, 'LLPIN: ABZ-3395', 'Shami Innovation and Technologies LLP'),
              (Icons.code_rounded, 'Full IP Ownership', 'Clean code & transparent pricing.'),
              (Icons.vpn_key_outlined, 'Lifetime Licenses', 'One-time keys for SMEs & Schools.'),
              (Icons.support_agent_rounded, 'Direct Engineering Desk', '+91 95484 50539'),
            ],
          ),
          Container(
            width: double.infinity,
            color: Colors.white,
            padding: EdgeInsets.symmetric(horizontal: isWide ? 40 : 18, vertical: 54),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 960),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: data.faqs.map((f) {
                    return Container(
                      margin: const EdgeInsets.only(bottom: 14),
                      decoration: BoxDecoration(
                        color: ShamiitPalette.softBg,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: ShamiitPalette.borderLight),
                      ),
                      child: ExpansionTile(
                        shape: const Border(),
                        collapsedShape: const Border(),
                        title: Text(
                          '${f['question'] ?? ''}',
                          style: ShamiitPalette.sans(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w700,
                              color: ShamiitPalette.ink),
                        ),
                        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 18),
                        children: [
                          Align(
                            alignment: Alignment.centerLeft,
                            child: Text(
                              '${f['answer'] ?? ''}',
                              style: ShamiitPalette.sans(
                                  fontSize: 14,
                                  color: ShamiitPalette.inkMuted,
                                  height: 1.6),
                            ),
                          ),
                        ],
                      ),
                    );
                  }).toList(),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class PublicInfoPageScreen extends ConsumerWidget {
  final String pageKey;

  const PublicInfoPageScreen({super.key, required this.pageKey});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(publicWebsiteProvider);
    final w = MediaQuery.sizeOf(context).width;
    final isWide = w >= 980;
    final dbDoc = data.legalByKey(pageKey);
    final fallbackSpec = _resolveFallback(pageKey);

    final title = '${dbDoc?['title'] ?? fallbackSpec.title}';
    final highlight = dbDoc != null ? '' : fallbackSpec.highlight;
    final subtitle = '${dbDoc?['subtitle'] ?? fallbackSpec.subtitle}';
    final rawMd = '${dbDoc?['content_md'] ?? ''}';

    return ShamiitPublicScaffold(
      activeNav: pageKey == 'blog' ? 'insights' : 'about',
      showCtaBanner: true,
      child: Column(
        children: [
          ShamiitInnerHero(
            breadcrumbs: [('Home', '/'), (title, '/$pageKey')],
            title: title,
            highlight: highlight,
            subtitle: subtitle,
            primaryLabel: 'Contact Us',
            onPrimary: () => context.go('/contact'),
            secondaryLabel: 'Software Store',
            onSecondary: () => context.go('/shop'),
            stripItems: [
              (Icons.verified_user_outlined, 'Shami Innovation and Technologies LLP', 'LLPIN: ABZ-3395 • MCA Registered'),
              (Icons.gavel_rounded, '${dbDoc?['badge'] ?? 'OFFICIAL GOVERNANCE'}', 'Effective ${dbDoc?['effective_date'] ?? '2026'}'),
            ],
          ),
          Container(
            width: double.infinity,
            color: Colors.white,
            padding: EdgeInsets.symmetric(horizontal: isWide ? 40 : 18, vertical: 52),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 960),
                child: rawMd.trim().isNotEmpty
                    ? Container(
                        width: double.infinity,
                        padding: EdgeInsets.all(isWide ? 32 : 20),
                        decoration: BoxDecoration(
                          color: ShamiitPalette.softBg,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: ShamiitPalette.borderLight),
                        ),
                        child: Text(
                          rawMd,
                          style: ShamiitPalette.sans(
                              fontSize: 14.5,
                              color: ShamiitPalette.ink,
                              height: 1.72),
                        ),
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: fallbackSpec.sections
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
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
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

  _InfoSpec _resolveFallback(String key) {
    switch (key) {
      case 'terms-of-service':
        return const _InfoSpec(
          title: 'Terms of',
          highlight: 'Service',
          subtitle:
              'Terms governing access to Shami Innovation and Technologies LLP (SHAMIIT) public digital properties and enterprise software agreements.',
          sections: [
            (
              '1. Company Identity & Acceptance',
              'This website is operated by Shami Innovation and Technologies LLP (LLPIN: ABZ-3395), registered in Greater Noida, Uttar Pradesh, India.'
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
              'Billing inquiries can be raised at info@shamiit.com with your invoice or order reference.'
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
              'Data Privacy & Security (DPDP Act 2023)',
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
