import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shamiit_core/config/app_config.dart';
import 'package:shamiit_core/services/master_api_service.dart';
import 'package:shamiit_core/widgets/master_ui_kit.dart';
import 'package:url_launcher/url_launcher.dart';

import 'public_website_provider.dart';
import '../../utils/currency_formatter.dart';
import 'widgets/shamiit_design_tokens.dart';
import 'widgets/shamiit_product_art.dart';
import 'widgets/shamiit_public_scaffold.dart';

part 'blog_faq_legal_part.dart';

String _formatPriceInr(num amount, {String currencyCode = 'INR'}) =>
    CurrencyFormatter.format(amount.round(), currencyCode: currencyCode);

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
    final storeProducts = data.purchasableProducts;
    final platformProducts = data.dedicatedPlatformProducts;
    final pipeline = data.pipelineProducts;

    final title = focused != null ? '${focused['name'] ?? ''}' : '${page['hero_title'] ?? 'Our'}';
    final highlight = focused != null
        ? '${focused['category'] ?? ''}'
        : '${page['hero_highlight'] ?? 'Products'}';
    final subtitle = focused != null
        ? '${focused['full_desc'] ?? focused['short_desc'] ?? ''}'
        : '${page['hero_subtitle'] ?? 'Purpose-built digital products that solve real-world problems across education, fitness, agriculture, careers and more.'}';

    Widget buildProductCardGrid(List<Map<String, dynamic>> list, {required bool isStore}) {
      return LayoutBuilder(
        builder: (context, constraints) {
          final cols = constraints.maxWidth >= 1060
              ? 3
              : (constraints.maxWidth >= 660 ? 2 : 1);
          const gap = 18.0;
          final cw = (constraints.maxWidth - gap * (cols - 1)) / cols;
          return Wrap(
            spacing: gap,
            runSpacing: gap,
            children: list.map((p) {
              final key = '${p['product_key'] ?? ''}';
              final accent = _productAccent(key);
              final status = '${p['status'] ?? 'Live'}';
              final route = _slugRoute('${p['href'] ?? ''}', key);
              final extUrl = '${p['external_url'] ?? ''}'.trim();
              final extLabel = '${p['external_label'] ?? ''}'.trim();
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
                      border: Border.all(color: accent.withValues(alpha: 0.16)),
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
                                borderRadius: BorderRadius.circular(11),
                              ),
                              child: Icon(_productIcon(key), color: accent, size: 22),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${p['name'] ?? ''}',
                                    style: ShamiitPalette.sans(
                                        fontSize: 16.5,
                                        fontWeight: FontWeight.w800,
                                        color: ShamiitPalette.ink),
                                  ),
                                  Text(
                                    '${p['category'] ?? ''}',
                                    style: ShamiitPalette.sans(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w700,
                                        color: accent),
                                  ),
                                ],
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 9, vertical: 4),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(99),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    width: 7,
                                    height: 7,
                                    decoration: BoxDecoration(
                                      color: isStore
                                          ? const Color(0xFF16A34A)
                                          : (extUrl.isNotEmpty
                                              ? const Color(0xFFD97706)
                                              : ShamiitPalette.violet),
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                  const SizedBox(width: 5),
                                  Text(
                                    isStore ? '$status • Store' : status,
                                    style: ShamiitPalette.sans(
                                        fontSize: 10.8,
                                        fontWeight: FontWeight.w700,
                                        color: ShamiitPalette.ink),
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
                          borderRadius: BorderRadius.circular(12),
                          child: Container(
                            height: 116,
                            width: double.infinity,
                            color: Colors.white,
                            child: _productArt(key),
                          ),
                        ),
                        const SizedBox(height: 14),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  isStore
                                      ? 'Explore & Buy License'
                                      : 'Explore Platform',
                                  style: ShamiitPalette.sans(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                      color: ShamiitPalette.violet),
                                ),
                                const SizedBox(width: 4),
                                const Icon(Icons.arrow_forward_rounded,
                                    size: 14, color: ShamiitPalette.violet),
                              ],
                            ),
                            if (extUrl.isNotEmpty)
                              InkWell(
                                onTap: () {
                                  final u = Uri.tryParse(extUrl);
                                  if (u != null) {
                                    launchUrl(u, mode: LaunchMode.externalApplication);
                                  }
                                },
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 10, vertical: 5),
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(99),
                                    border: Border.all(
                                        color: accent.withValues(alpha: 0.35)),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        extLabel.isNotEmpty
                                            ? extLabel
                                            : extUrl.replaceFirst(RegExp(r'^https?://'), ''),
                                        style: ShamiitPalette.sans(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w800,
                                            color: accent),
                                      ),
                                      const SizedBox(width: 4),
                                      Icon(Icons.open_in_new_rounded,
                                          size: 12, color: accent),
                                    ],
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
      );
    }

    return ShamiitPublicScaffold(
      activeNav: 'products',
      pageKey: 'products',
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
            primaryRoute: focused != null
                ? Uri(path: '/book-a-meeting', queryParameters: {
                    'purpose': 'Product Demo',
                    if ('${focused['name'] ?? ''}'.trim().isNotEmpty) 'product': '${focused['name'] ?? ''}'.trim(),
                    if ('${focused['product_key'] ?? focused['slug'] ?? ''}'.trim().isNotEmpty)
                      'slug': '${focused['product_key'] ?? focused['slug'] ?? ''}'.trim(),
                    if ('${focused['category'] ?? ''}'.trim().isNotEmpty) 'category': '${focused['category'] ?? ''}'.trim(),
                  }).toString()
                : '/portfolio',
            onPrimary: () {
              if (focused != null) {
                final pName = '${focused['name'] ?? ''}'.trim();
                final pSlug = '${focused['product_key'] ?? focused['slug'] ?? ''}'.trim();
                final pCat = '${focused['category'] ?? ''}'.trim();
                final qp = <String, String>{
                  'purpose': 'Product Demo',
                  if (pName.isNotEmpty) 'product': pName,
                  if (pSlug.isNotEmpty) 'slug': pSlug,
                  if (pCat.isNotEmpty) 'category': pCat,
                };
                shamiitSmartNavigate(context, Uri(path: '/book-a-meeting', queryParameters: qp).toString());
              } else {
                shamiitSmartNavigate(context, '/portfolio');
              }
            },
            secondaryLabel: focused != null ? 'All SHAMIIT Products' : '${page['secondary_cta_label'] ?? 'Open Software Store'}',
            secondaryRoute: focused != null ? '/products' : '/shop',
            onSecondary: () => shamiitSmartNavigate(context, focused != null ? '/products' : '/shop'),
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

          // Categorized Product Ecosystem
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
                    if (!data.loaded && data.products.isEmpty)
                      const Padding(
                        padding: EdgeInsets.all(32),
                        child: Center(child: CircularProgressIndicator()),
                      )
                    else ...[
                      if (storeProducts.isNotEmpty) ...[
                        Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.end,
                          spacing: 20,
                          runSpacing: 12,
                          children: [
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  focused != null
                                      ? 'Commercial Software in Our Store'
                                      : data.sectionText('products', 'store_title',
                                          'Commercial Software in Our Store'),
                                  style: ShamiitPalette.serif(
                                      fontSize: isWide ? 34 : 25,
                                      color: ShamiitPalette.ink),
                                ),
                                const SizedBox(height: 5),
                                ConstrainedBox(
                                  constraints: const BoxConstraints(maxWidth: 680),
                                  child: Text(
                                    data.sectionText(
                                      'products',
                                      'store_subtitle',
                                      'Self-serve software products with official lifetime activation licenses available for direct purchase in our Store.',
                                    ),
                                    style: ShamiitPalette.sans(
                                        fontSize: 14,
                                        color: ShamiitPalette.inkMuted),
                                  ),
                                ),
                              ],
                            ),
                            ShamiitRouteLink(
                              route: '/shop',
                              child: FilledButton.icon(
                                onPressed: () => context.go('/shop'),
                                icon: const Icon(Icons.storefront_outlined, size: 17),
                                label: const Text('Open Software Store'),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 24),
                        buildProductCardGrid(storeProducts, isStore: true),
                        const SizedBox(height: 48),
                      ],
                      if (platformProducts.isNotEmpty) ...[
                        Text(
                          data.sectionText('products', 'platforms_title',
                              'Dedicated Platforms & External Portals'),
                          style: ShamiitPalette.serif(
                              fontSize: isWide ? 32 : 24,
                              color: ShamiitPalette.ink),
                        ),
                        const SizedBox(height: 5),
                        Text(
                          data.sectionText(
                            'products',
                            'platforms_subtitle',
                            'Enterprise institutional platforms and independent portals such as offcampuscareer.com — operated separately from the license store.',
                          ),
                          style: ShamiitPalette.sans(
                              fontSize: 14, color: ShamiitPalette.inkMuted),
                        ),
                        const SizedBox(height: 24),
                        buildProductCardGrid(platformProducts, isStore: false),
                      ],
                    ],

                    if (pipeline.isNotEmpty) ...[
                      const SizedBox(height: 48),
                      Wrap(
                        spacing: 14,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            data.sectionText('products', 'pipeline_title', 'Innovation Pipeline'),
                            style: ShamiitPalette.serif(
                                fontSize: isWide ? 28 : 22,
                                color: ShamiitPalette.ink),
                          ),
                          Text(
                            data.sectionText(
                              'products',
                              'pipeline_subtitle',
                              'Next-generation products and research initiatives from SHAMIIT (not yet commercially released).',
                            ),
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
              href = AppConfig.toRelativeIfSameOrigin(href);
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
            if (key.contains('edushamiit')) ...[
              ShamiitGradientButton(
                label: 'Explore ERP Features →',
                route: '/edushamiit-features',
                onPressed: () => context.go('/edushamiit-features'),
              ),
              OutlinedButton.icon(
                onPressed: () => context.go('/partner-program'),
                icon: const Icon(Icons.handshake_outlined, size: 16),
                label: const Text('Become EduSHAMIIT Partner'),
              ),
              OutlinedButton.icon(
                onPressed: () => context.go('/partner/onboarding/personal-details'),
                icon: const Icon(Icons.rocket_launch_outlined, size: 16),
                label: const Text('Start Partner Onboarding'),
              ),
              TextButton.icon(
                onPressed: () => context.go('/partner/application/track'),
                icon: const Icon(Icons.track_changes_rounded, size: 16),
                label: const Text('Track Application'),
              ),
            ],
            if ('${product['external_url'] ?? ''}'.trim().isNotEmpty)
              ShamiitGradientButton(
                label: '${product['external_label'] ?? ''}'.trim().isNotEmpty
                    ? '${product['external_label']} ↗'
                    : 'Visit Official Website ↗',
                icon: Icons.open_in_new_rounded,
                onPressed: () {
                  final u = Uri.tryParse('${product['external_url']}'.trim());
                  if (u != null) {
                    launchUrl(u, mode: LaunchMode.externalApplication);
                  }
                },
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
    final page = highlightDifferentiators ? data.page('testimonial') : data.page('about');
    final activePageKey = highlightDifferentiators ? 'testimonial' : 'about';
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
      activeNav: highlightDifferentiators ? 'about' : 'about',
      pageKey: activePageKey,
      bannerTitle: 'Let’s build what’s next ',
      bannerHighlight: 'together.',
      bannerSub:
          'Partner with Shami Innovation and Technologies LLP for dependable, scalable technology solutions.',
      bannerButtonLabel: 'Start a Project',
      bannerButtonRoute: '/start-a-project',
      child: Column(
        children: [
          ShamiitInnerHero(
            breadcrumbs: highlightDifferentiators
                ? const [('Home', '/'), ('About Us', '/about'), ('Testimonials', '/testimonial')]
                : const [('Home', '/'), ('About Us', '/about')],
            title: '${page['hero_title'] ?? (highlightDifferentiators ? 'Trusted by Clients &' : 'About')}',
            highlight: '${page['hero_highlight'] ?? (highlightDifferentiators ? 'Institutional Partners' : 'SHAMIIT')}',
            subtitle:
                '${page['hero_subtitle'] ?? (highlightDifferentiators ? 'Real feedback from schools, coaching directors, fitness studio owners, founders, and enterprise leaders.' : 'A technology company engineering intelligent software, scalable platforms and impactful digital products.')}',
            primaryLabel: '${page['primary_cta_label'] ?? 'Get to Know Us'}',
            onPrimary: () {
              final ctx = storyKey.currentContext;
              if (ctx != null) {
                Scrollable.ensureVisible(ctx,
                    duration: const Duration(milliseconds: 420));
              }
            },
            secondaryLabel: '${page['secondary_cta_label'] ?? 'Join Our Team'}',
            secondaryRoute: '/careers',
            onSecondary: () => shamiitSmartNavigate(context, '/careers'),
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

