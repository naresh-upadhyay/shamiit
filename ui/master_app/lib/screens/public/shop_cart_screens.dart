import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shamiit_core/services/master_api_service.dart';
import 'package:shamiit_core/services/system_lookup_service.dart';
import 'package:shamiit_core/utils/js_helper.dart'
    show openRazorpayCheckout, openZohoPaymentsCheckout;
import 'package:shamiit_core/widgets/dropdowns/dropdowns.dart'
    show AppSearchableDropdownFormField;
import 'package:shamiit_core/widgets/master_ui_kit.dart';
import 'package:url_launcher/url_launcher.dart';

import 'public_website_provider.dart';
import '../../utils/currency_formatter.dart';
import 'widgets/shamiit_design_tokens.dart';
import 'widgets/shamiit_public_scaffold.dart';

String _formatInr(double amount, {String currencyCode = 'INR'}) {
  return CurrencyFormatter.format(amount.round(), currencyCode: currencyCode);
}

Widget _shopProductThumb(String? imageUrl, String productKey) {
  final k = productKey.toLowerCase();
  String asset = 'assets/images/hero_products_3d.jpg';
  if (k.contains('school') && !k.contains('erp')) {
    asset = 'assets/images/product_apna_school_3d.jpg';
  } else if (k.contains('coach')) {
    asset = 'assets/images/product_apni_coaching.jpg';
  } else if (k.contains('gym')) {
    asset = 'assets/images/product_meri_gym.jpg';
  } else if (k.contains('erp')) {
    asset = 'assets/images/product_edushamiit_erp_3d.jpg';
  }
  return Image.asset(
    asset,
    fit: BoxFit.cover,
    errorBuilder: (_, __, ___) => Container(
      color: ShamiitPalette.navyCard,
      alignment: Alignment.center,
      child: const Icon(Icons.vpn_key_rounded, color: ShamiitPalette.cyan, size: 32),
    ),
  );
}

Future<void> _openTrackOrderDialog(BuildContext context) async {
  final refCtrl = TextEditingController();
  final emailCtrl = TextEditingController();
  bool busy = false;
  String? errorMsg;
  Map<String, dynamic>? order;

  await showDialog<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setS) => AlertDialog(
        title: const Text('Track Store Order & License Key'),
        content: SizedBox(
          width: 450,
          child: SingleChildScrollView(
            padding: const EdgeInsets.only(top: 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: refCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Order Reference *',
                    hintText: 'e.g. SHM-ORD-123456',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: emailCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Billing Email Address *',
                    border: OutlineInputBorder(),
                  ),
                ),
                if (errorMsg != null) ...[
                  const SizedBox(height: 10),
                  Text(errorMsg!, style: const TextStyle(color: Color(0xFFDC2626), fontSize: 12.5)),
                ],
                if (order != null) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: ShamiitPalette.softBg,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: ShamiitPalette.borderLight),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Order ${order!['order_ref'] ?? ''}', style: const TextStyle(fontWeight: FontWeight.w800)),
                        Text('Status: ${order!['status'] ?? ''} • Subtotal: ₹${order!['subtotal_inr'] ?? 0}'),
                        if ((order!['license_key'] ?? '').toString().isNotEmpty)
                          SelectableText(
                            'License Key: ${order!['license_key']}',
                            style: const TextStyle(color: Color(0xFF059669), fontWeight: FontWeight.w800),
                          ),
                        if ((order!['refund_status'] ?? '').toString().isNotEmpty)
                          Text(
                            'Refund: ${order!['refund_status']} (₹${order!['refund_amount'] ?? order!['subtotal_inr'] ?? 0}) — ${order!['refund_reason'] ?? ''}',
                            style: const TextStyle(color: Color(0xFFDC2626), fontWeight: FontWeight.w600),
                          ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
          FilledButton(
            onPressed: busy
                ? null
                : () async {
                    if (refCtrl.text.trim().isEmpty || emailCtrl.text.trim().isEmpty) {
                      setS(() => errorMsg = 'Order reference and billing email are required.');
                      return;
                    }
                    setS(() { busy = true; errorMsg = null; });
                    try {
                      final r = await MasterApiService().get(
                        '/api/public/website/shop-order/track',
                        query: {
                          'order_ref': refCtrl.text.trim(),
                          'email': emailCtrl.text.trim(),
                        },
                      );
                      setS(() {
                        order = r['data'] is Map ? Map<String, dynamic>.from(r['data']) : {};
                        busy = false;
                      });
                    } catch (e) {
                      setS(() {
                        errorMsg = e.toString().replaceAll('Exception: ', '');
                        busy = false;
                      });
                    }
                  },
            child: Text(busy ? 'Looking up...' : 'Track Order'),
          ),
        ],
      ),
    ),
  );
}

// ---------------------------------------------------------------------------
// 1. SOFTWARE LICENSE STORE SCREEN (/shop)
// ---------------------------------------------------------------------------

class ShopStoreScreen extends ConsumerWidget {
  const ShopStoreScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(publicWebsiteProvider);
    final cart = ref.watch(cartProvider);
    final page = data.page('shop');
    final w = MediaQuery.sizeOf(context).width;
    final isWide = w >= 1020;

    final heroTitle = '${page['hero_title'] ?? ''}'.trim().isNotEmpty
        ? '${page['hero_title']}'
        : 'Official Software';
    final heroHighlight = '${page['hero_highlight'] ?? ''}'.trim().isNotEmpty
        ? '${page['hero_highlight']}'
        : 'License Store';
    final heroSub = '${page['hero_subtitle'] ?? ''}'.trim().isNotEmpty
        ? '${page['hero_subtitle']}'
        : 'One-time lifetime product license keys for Apna School, Apni Coaching, and Meri Gym (India & Global Editions). Zero recurring monthly fees.';

    final catalogTitle = data.sectionText(
        'shop', 'catalog_title', 'Commercial Software Licenses');
    final catalogSub = data.sectionText(
        'shop',
        'catalog_subtitle',
        'Authentic product activation keys synchronized from our official SHAMIIT store catalog.');
    final nonStorePlatforms = data.dedicatedPlatformProducts;

    return ShamiitPublicScaffold(
      activeNav: 'store',
      pageKey: 'shop',
      bannerTitle: 'Need Multi-Branch ERP or ',
      bannerHighlight: 'Custom Software?',
      bannerSub:
          'Looking for institutional EduSHAMIIT deployments or custom web & AI applications tailored to your team? Let’s scope it.',
      bannerButtonLabel: 'Start a Project',
      bannerButtonRoute: '/start-a-project',
      child: Column(
        children: [
          ShamiitInnerHero(
            breadcrumbs: const [
              ('Home', '/'),
              ('Software Store', '/shop'),
            ],
            title: heroTitle,
            highlight: heroHighlight,
            subtitle: heroSub,
            heroImageAsset: 'assets/images/hero_products_3d.jpg',
            primaryLabel: cart.totalCount > 0
                ? 'View Cart (${cart.totalCount})'
                : '${page['secondary_cta_label'] ?? 'Explore All Products'}',
            primaryRoute: cart.totalCount > 0 ? '/cart' : '/products',
            onPrimary: () =>
                shamiitSmartNavigate(context, cart.totalCount > 0 ? '/cart' : '/products'),
            secondaryLabel: 'Licensing Support',
            secondaryRoute: '/contact',
            onSecondary: () => shamiitSmartNavigate(context, '/contact'),
            stripItems: [
              const (Icons.vpn_key_outlined, 'Lifetime Activation Keys', 'Pay once, activate permanently.'),
              const (Icons.verified_user_outlined, 'Official SHAMIIT LLP', 'Delivered with PDF license certificate.'),
              const (Icons.cloud_done_outlined, 'Google Drive Sync Ready', '100% customer data ownership.'),
              (Icons.support_agent_rounded, 'Direct Support', '${data.contactPhone} • ${data.contactEmail}'),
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
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                catalogTitle,
                                style: ShamiitPalette.serif(
                                  fontSize: isWide ? 34 : 26,
                                  color: ShamiitPalette.ink,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                catalogSub,
                                style: ShamiitPalette.sans(
                                  fontSize: 14,
                                  color: ShamiitPalette.inkMuted,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Wrap(
                          spacing: 10,
                          runSpacing: 8,
                          children: [
                            OutlinedButton.icon(
                              onPressed: () => _openTrackOrderDialog(context),
                              icon: const Icon(Icons.receipt_long_rounded, size: 17),
                              label: const Text('Track Order / License'),
                            ),
                            if (cart.totalCount > 0)
                              ShamiitRouteLink(
                                route: '/cart',
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 16, vertical: 10),
                                  decoration: BoxDecoration(
                                    gradient: ShamiitPalette.ctaGradient,
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(Icons.shopping_cart_checkout_rounded,
                                          size: 18, color: Colors.white),
                                      const SizedBox(width: 8),
                                      Text(
                                        'Cart (${cart.totalCount}) • ${_formatInr(cart.subtotalInr)}',
                                        style: ShamiitPalette.sans(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w700,
                                            color: Colors.white),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: 28),
                    if (!data.loaded && data.shopItems.isEmpty)
                      const Padding(
                        padding: EdgeInsets.all(40),
                        child: Center(child: CircularProgressIndicator()),
                      )
                    else
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final cols = constraints.maxWidth >= 960 ? 2 : 1;
                          const gap = 20.0;
                          final cw = (constraints.maxWidth - gap * (cols - 1)) / cols;
                          return Wrap(
                            spacing: gap,
                            runSpacing: gap,
                            children: data.shopItems.map((item) {
                              final sku = '${item['sku'] ?? ''}';
                              final slug = '${item['slug'] ?? ''}';
                              final pk = '${item['product_key'] ?? ''}';
                              final regPrice = (item['regular_price_inr'] as num?)?.toDouble() ?? 0;
                              final salePrice = (item['sale_price_inr'] as num?)?.toDouble() ?? 0;
                              final badge = '${item['badge_text'] ?? 'Official License'}';
                              final features = (item['features'] as List<dynamic>? ?? [])
                                  .take(4)
                                  .map((e) => '$e')
                                  .toList();
                              return SizedBox(
                                width: cw,
                                child: Container(
                                  padding: const EdgeInsets.all(22),
                                  decoration: BoxDecoration(
                                    color: ShamiitPalette.softBg,
                                    borderRadius: BorderRadius.circular(20),
                                    border: Border.all(color: ShamiitPalette.borderLight),
                                  ),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          ClipRRect(
                                            borderRadius: BorderRadius.circular(14),
                                            child: SizedBox(
                                              width: 112,
                                              height: 84,
                                              child: _shopProductThumb(
                                                  item['image_url']?.toString(), pk),
                                            ),
                                          ),
                                          const SizedBox(width: 16),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment: CrossAxisAlignment.start,
                                              children: [
                                                Container(
                                                  padding: const EdgeInsets.symmetric(
                                                      horizontal: 10, vertical: 4),
                                                  decoration: BoxDecoration(
                                                    color: ShamiitPalette.violet
                                                        .withValues(alpha: 0.12),
                                                    borderRadius: BorderRadius.circular(99),
                                                  ),
                                                  child: Text(
                                                    badge,
                                                    style: ShamiitPalette.sans(
                                                        fontSize: 11,
                                                        fontWeight: FontWeight.w700,
                                                        color: ShamiitPalette.violet),
                                                  ),
                                                ),
                                                const SizedBox(height: 8),
                                                Text(
                                                  '${item['title'] ?? ''}',
                                                  style: ShamiitPalette.sans(
                                                      fontSize: 17,
                                                      fontWeight: FontWeight.w800,
                                                      color: ShamiitPalette.ink),
                                                ),
                                                const SizedBox(height: 3),
                                                Text(
                                                  'SKU: $sku • ${item['edition'] ?? ''}',
                                                  style: ShamiitPalette.sans(
                                                      fontSize: 11.8,
                                                      fontWeight: FontWeight.w600,
                                                      color: ShamiitPalette.inkMuted),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 14),
                                      Text(
                                        '${item['short_desc'] ?? ''}',
                                        style: ShamiitPalette.sans(
                                            fontSize: 13.5,
                                            color: ShamiitPalette.inkMuted,
                                            height: 1.5),
                                      ),
                                      const SizedBox(height: 14),
                                      ...features.map((f) => Padding(
                                            padding: const EdgeInsets.only(bottom: 6),
                                            child: Row(
                                              crossAxisAlignment: CrossAxisAlignment.start,
                                              children: [
                                                const Icon(Icons.check_circle_rounded,
                                                    size: 16,
                                                    color: Color(0xFF16A34A)),
                                                const SizedBox(width: 8),
                                                Expanded(
                                                  child: Text(
                                                    f,
                                                    style: ShamiitPalette.sans(
                                                        fontSize: 12.6,
                                                        color: ShamiitPalette.ink,
                                                        fontWeight: FontWeight.w500),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          )),
                                      const Divider(height: 24),
                                      Wrap(
                                        spacing: 14,
                                        runSpacing: 12,
                                        crossAxisAlignment: WrapCrossAlignment.center,
                                        alignment: WrapAlignment.spaceBetween,
                                        children: [
                                          Row(
                                            mainAxisSize: MainAxisSize.min,
                                            crossAxisAlignment: CrossAxisAlignment.baseline,
                                            textBaseline: TextBaseline.alphabetic,
                                            children: [
                                              Text(
                                                _formatInr(salePrice),
                                                style: ShamiitPalette.sans(
                                                    fontSize: 24,
                                                    fontWeight: FontWeight.w800,
                                                    color: ShamiitPalette.ink),
                                              ),
                                              const SizedBox(width: 8),
                                              if (regPrice > salePrice)
                                                Text(
                                                  _formatInr(regPrice),
                                                  style: ShamiitPalette.sans(
                                                    fontSize: 14,
                                                    color: ShamiitPalette.inkMuted,
                                                    decoration: TextDecoration.lineThrough,
                                                  ),
                                                ),
                                            ],
                                          ),
                                          Wrap(
                                            spacing: 10,
                                            runSpacing: 8,
                                            children: [
                                              ShamiitRouteLink(
                                                route: '/product/$slug',
                                                child: Container(
                                                  padding: const EdgeInsets.symmetric(
                                                      horizontal: 14, vertical: 10),
                                                  decoration: BoxDecoration(
                                                    color: Colors.white,
                                                    borderRadius: BorderRadius.circular(11),
                                                    border: Border.all(
                                                        color: ShamiitPalette.borderLight),
                                                  ),
                                                  child: Text(
                                                    'License Specs',
                                                    style: ShamiitPalette.sans(
                                                        fontSize: 12.8,
                                                        fontWeight: FontWeight.w700,
                                                        color: ShamiitPalette.ink),
                                                  ),
                                                ),
                                              ),
                                              ShamiitGradientButton(
                                                label: 'Add to Cart',
                                                icon: Icons.add_shopping_cart_rounded,
                                                padding: const EdgeInsets.symmetric(
                                                    horizontal: 16, vertical: 10),
                                                fontSize: 12.8,
                                                borderRadius: 11,
                                                onPressed: () async {
                                                  await ref
                                                      .read(cartProvider.notifier)
                                                      .addShopItem(item);
                                                  if (context.mounted) {
                                                    showMasterToast(context,
                                                        'Added "${item['title']}" to Cart');
                                                  }
                                                },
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
                    if (nonStorePlatforms.isNotEmpty) ...[
                      const SizedBox(height: 44),
                      Container(
                        padding: EdgeInsets.all(isWide ? 24 : 18),
                        decoration: BoxDecoration(
                          color: ShamiitPalette.softBg,
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(color: ShamiitPalette.borderLight),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              data.sectionText('shop', 'non_store_note_title',
                                  'Looking for Dedicated Platforms or External Portals?'),
                              style: ShamiitPalette.sans(
                                  fontSize: 16.5,
                                  fontWeight: FontWeight.w800,
                                  color: ShamiitPalette.ink),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              data.sectionText('shop', 'non_store_note_subtitle',
                                  'These platforms operate outside the self-serve software license Store.'),
                              style: ShamiitPalette.sans(
                                  fontSize: 13.2,
                                  color: ShamiitPalette.inkMuted),
                            ),
                            const SizedBox(height: 14),
                            Wrap(
                              spacing: 10,
                              runSpacing: 10,
                              children: nonStorePlatforms.map((p) {
                                final ext = '${p['external_url'] ?? ''}'.trim();
                                final name = '${p['name'] ?? ''}';
                                return ActionChip(
                                  backgroundColor: Colors.white,
                                  avatar: Icon(
                                    ext.isNotEmpty
                                        ? Icons.open_in_new_rounded
                                        : Icons.layers_outlined,
                                    size: 16,
                                    color: ShamiitPalette.violet,
                                  ),
                                  label: Text(
                                    ext.isNotEmpty
                                        ? '$name (${ext.replaceFirst(RegExp(r'^https?://'), '')})'
                                        : name,
                                    style: ShamiitPalette.sans(
                                        fontSize: 12.8,
                                        fontWeight: FontWeight.w700,
                                        color: ShamiitPalette.ink),
                                  ),
                                  onPressed: () async {
                                    if (ext.isNotEmpty) {
                                      final u = Uri.tryParse(ext);
                                      if (u != null) {
                                        await launchUrl(u,
                                            mode: LaunchMode.externalApplication);
                                        return;
                                      }
                                    }
                                    var r = '${p['href'] ?? '/products'}'.trim();
                                    if (r.length > 1 && r.endsWith('/')) {
                                      r = r.substring(0, r.length - 1);
                                    }
                                    if (context.mounted) context.go(r);
                                  },
                                );
                              }).toList(),
                            ),
                          ],
                        ),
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

// ---------------------------------------------------------------------------
// 2. SHOPPING CART & VERIFIED CHECKOUT SCREEN (/cart & /checkout)
// ---------------------------------------------------------------------------

class CartCheckoutScreen extends ConsumerStatefulWidget {
  const CartCheckoutScreen({super.key});

  @override
  ConsumerState<CartCheckoutScreen> createState() => _CartCheckoutScreenState();
}

class _CartCheckoutScreenState extends ConsumerState<CartCheckoutScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _orgCtrl = TextEditingController();
  final _cityCtrl = TextEditingController();
  final _notesCtrl = TextEditingController();
  static const _defaultCountries = ['India', 'International / Global'];
  static const _defaultPaymentPrefs = [
    'UPI / Card / Net Banking (Online Priority)',
    'UPI / Razorpay / Net Banking',
    'Zoho Payments (UPI / Card / Net Banking)',
    'NEFT / IMPS Bank Transfer',
    'International Card / Wire Transfer',
  ];
  List<String> _countries = List<String>.from(_defaultCountries);
  List<String> _paymentPrefs = List<String>.from(_defaultPaymentPrefs);
  String _country = 'India';
  String _paymentPref = 'UPI / Card / Net Banking (Online Priority)';
  String _preferredGateway = 'AUTO';
  Map<String, dynamic> _gatewayMeta = {};
  bool _submitting = false;
  bool _payingOnline = false;
  Map<String, dynamic>? _submittedOrder;
  Map<String, dynamic>? _smartCollectVa;

  @override
  void initState() {
    super.initState();
    Future.wait([
      SystemLookupService.instance.getLabels('CHECKOUT_REGION', isPublic: true, fallback: _defaultCountries),
      SystemLookupService.instance.getLabels('CHECKOUT_PAYMENT_MODE', isPublic: true, fallback: _defaultPaymentPrefs),
    ]).then((res) {
      if (!mounted) return;
      setState(() {
        if (res[0].isNotEmpty) {
          _countries = res[0];
          if (!_countries.contains(_country)) _country = _countries.first;
        }
        if (res[1].isNotEmpty) {
          _paymentPrefs = res[1];
          if (!_paymentPrefs.contains(_paymentPref)) _paymentPref = _paymentPrefs.first;
        }
      });
    });
    MasterApiService().get('/api/public/website/payment-gateways').then((res) {
      if (!mounted) return;
      final data = (res['data'] as Map?)?.cast<String, dynamic>() ?? {};
      setState(() => _gatewayMeta = data);
    }).catchError((_) {});
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _emailCtrl.dispose();
    _phoneCtrl.dispose();
    _orgCtrl.dispose();
    _cityCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  Future<void> _submitOrder() async {
    final cart = ref.read(cartProvider);
    if (cart.items.isEmpty) {
      showMasterToast(context, 'Your cart is empty.', isError: true);
      return;
    }
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() => _submitting = true);
    try {
      final res = await MasterApiService().post('/api/public/website/shop-order', {
        'customer_name': _nameCtrl.text.trim(),
        'customer_email': _emailCtrl.text.trim(),
        'customer_phone': _phoneCtrl.text.trim(),
        'organization_name': _orgCtrl.text.trim(),
        'billing_city': _cityCtrl.text.trim(),
        'billing_country': _country,
        'payment_method_pref': _paymentPref,
        'items': cart.items
            .map((e) => {'sku': e.sku, 'quantity': e.quantity})
            .toList(),
        'notes': _notesCtrl.text.trim(),
      });
      final orderData = Map<String, dynamic>.from(res['data'] as Map? ?? {});
      await ref.read(cartProvider.notifier).clear();
      if (!mounted) return;
      setState(() {
        _submittedOrder = orderData;
        _submitting = false;
      });
      showMasterToast(
          context, 'Order ${orderData['order_ref'] ?? ''} submitted!');
      final prefLower = _paymentPref.toLowerCase();
      if (prefLower.contains('neft') ||
          prefLower.contains('imps') ||
          prefLower.contains('bank') && prefLower.contains('transfer') ||
          prefLower.contains('rtgs')) {
        await _generateSmartCollectVa(orderData);
      } else if (prefLower.contains('razorpay') ||
          prefLower.contains('zoho') ||
          prefLower.contains('upi') ||
          prefLower.contains('online')) {
        await _payOrderOnline(orderData);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _submitting = false);
      showMasterToast(context, e.toString(), isError: true);
    }
  }

  Future<void> _generateSmartCollectVa(Map<String, dynamic> orderData) async {
    final orderRef = '${orderData['order_ref'] ?? ''}'.trim();
    final email = '${orderData['customer_email'] ?? ''}'.trim();
    if (orderRef.isEmpty || email.isEmpty) return;
    setState(() => _payingOnline = true);
    try {
      final res = await MasterApiService().post(
        '/api/public/website/shop-order/create-smart-collect',
        {'order_ref': orderRef, 'customer_email': email},
      );
      final va = Map<String, dynamic>.from(res['data'] as Map? ?? {});
      if (!mounted) return;
      setState(() {
        _smartCollectVa = va;
        _payingOnline = false;
      });
      showMasterToast(context, 'Dedicated RTGS/NEFT/IMPS Virtual Account ready!');
    } catch (_) {
      if (mounted) setState(() => _payingOnline = false);
    }
  }

  Future<void> _payOrderOnline(Map<String, dynamic> orderData) async {
    final orderRef = '${orderData['order_ref'] ?? ''}'.trim();
    final email = '${orderData['customer_email'] ?? ''}'.trim();
    if (orderRef.isEmpty || email.isEmpty) return;
    setState(() => _payingOnline = true);
    try {
      String reqGateway = _preferredGateway;
      if (_paymentPref.toLowerCase().contains('zoho') && reqGateway == 'AUTO') {
        reqGateway = 'ZOHO_PAYMENTS';
      } else if (_paymentPref.toLowerCase().contains('razorpay') &&
          !_paymentPref.toLowerCase().contains('priority') &&
          reqGateway == 'AUTO') {
        reqGateway = 'RAZORPAY';
      }
      final gwOrderRes = await MasterApiService().post(
        '/api/public/website/shop-order/create-checkout',
        {
          'order_ref': orderRef,
          'customer_email': email,
          if (reqGateway != 'AUTO') 'gateway_provider': reqGateway,
        },
      );
      final gw = Map<String, dynamic>.from(gwOrderRes['data'] as Map? ?? {});
      final provider = '${gw['provider'] ?? 'RAZORPAY'}'.toUpperCase();
      final prefill = Map<String, dynamic>.from(gw['prefill'] as Map? ?? {});
      Map<String, dynamic> result;
      String? zohoSessionId;

      if (provider == 'ZOHO_PAYMENTS') {
        final accountId = '${gw['account_id'] ?? ''}'.trim();
        final apiKey = '${gw['api_key'] ?? ''}'.trim();
        zohoSessionId = '${gw['payments_session_id'] ?? ''}'.trim();
        if (accountId.isEmpty || apiKey.isEmpty || zohoSessionId.isEmpty) {
          if (mounted) setState(() => _payingOnline = false);
          return;
        }
        result = await openZohoPaymentsCheckout(
          accountId: accountId,
          apiKey: apiKey,
          paymentsSessionId: zohoSessionId,
          amount: '${gw['amount'] ?? '0'}',
          currency: '${gw['currency'] ?? 'INR'}',
          businessName: 'SHAMIIT — Shami Innovation & Technologies LLP',
          description: 'Software License Order $orderRef',
          domain: '${gw['domain'] ?? 'IN'}',
          isSandbox: gw['is_sandbox'] == true,
          prefillName: prefill['name']?.toString(),
          prefillEmail: prefill['email']?.toString(),
        );
      } else {
        final keyId = '${gw['key_id'] ?? ''}'.trim();
        final rzpOrderId = '${gw['order_id'] ?? ''}'.trim();
        final amountPaise = (gw['amount_paise'] as num?)?.toInt() ?? 0;
        if (keyId.isEmpty || rzpOrderId.isEmpty || amountPaise <= 0) {
          if (mounted) setState(() => _payingOnline = false);
          return;
        }
        result = await openRazorpayCheckout(
          keyId: keyId,
          orderId: rzpOrderId,
          amountPaise: amountPaise,
          currency: '${gw['currency'] ?? 'INR'}',
          companyName: 'SHAMIIT — Shami Innovation & Technologies LLP',
          description: 'Software License Order $orderRef',
          prefillName: prefill['name']?.toString(),
          prefillEmail: prefill['email']?.toString(),
        );
      }

      if (result['status'] == 'success') {
        final verifyRes = await MasterApiService().post(
          '/api/public/website/shop-order/verify-checkout',
          {
            'order_ref': orderRef,
            'gateway_provider': provider,
            if (provider == 'ZOHO_PAYMENTS') ...{
              'payments_session_id': result['payments_session_id'] ?? zohoSessionId,
              'gateway_payment_id': result['payment_id'],
              'gateway_signature': result['signature'],
            } else ...{
              'gateway_order_id': result['razorpay_order_id'],
              'gateway_payment_id': result['razorpay_payment_id'],
              'gateway_signature': result['razorpay_signature'],
            },
          },
        );
        final verified = Map<String, dynamic>.from(verifyRes['data'] as Map? ?? {});
        if (!mounted) return;
        setState(() {
          _submittedOrder = {
            ...orderData,
            ...verified,
            'status': 'paid',
            'message':
                'Payment verified via ${provider == 'ZOHO_PAYMENTS' ? 'Zoho Payments' : 'Razorpay'}! Order $orderRef is paid — our licensing team will email your signed License Certificate PDF shortly.',
          };
          _payingOnline = false;
        });
        showMasterToast(context, 'Payment verified for $orderRef!');
      } else {
        if (!mounted) return;
        setState(() => _payingOnline = false);
        final err = result['error']?.toString() ?? '';
        if (err.isNotEmpty) {
          showMasterToast(context, err, isError: result['status'] == 'failed');
        }
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _payingOnline = false);
      // Graceful fallback if Razorpay Vault keys are not yet configured
      if (!e.toString().contains('503')) {
        showMasterToast(
          context,
          'Online checkout unavailable right now; your order $orderRef is saved for assisted verification.',
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final cart = ref.watch(cartProvider);
    final siteData = ref.watch(publicWebsiteProvider);
    final w = MediaQuery.sizeOf(context).width;
    final isWide = w >= 1020;

    return ShamiitPublicScaffold(
      activeNav: 'store',
      pageKey: 'shop',
      bannerTitle: 'Need Volume Licensing or ',
      bannerHighlight: 'Assisted Payment?',
      bannerSub:
          'Reach our official SHAMIIT LLP licensing team on WhatsApp (${siteData.contactPhone}) or email (${siteData.contactEmail}) for GST invoices and bulk activation.',
      bannerButtonLabel: 'Contact Licensing Team',
      bannerButtonRoute: '/contact',
      child: Column(
        children: [
          ShamiitInnerHero(
            breadcrumbs: const [
              ('Home', '/'),
              ('Store', '/shop'),
              ('Cart & Checkout', '/cart'),
            ],
            title: 'Shopping Cart &',
            highlight: 'License Checkout',
            subtitle:
                'Review your selected SHAMIIT software licenses, adjust quantities, and submit your verified order to receive your official activation key.',
            heroImageAsset: 'assets/images/hero_products_3d.jpg',
            primaryLabel: 'Browse More Licenses',
            primaryRoute: '/shop',
            onPrimary: () => shamiitSmartNavigate(context, '/shop'),
            secondaryLabel: 'All Products',
            secondaryRoute: '/products',
            onSecondary: () => shamiitSmartNavigate(context, '/products'),
            stripItems: const [
              (Icons.lock_outline_rounded, 'Verified Checkout', 'Authoritative server pricing & audit trail.'),
              (Icons.picture_as_pdf_outlined, 'License Certificate PDF', 'Issued directly for your institution.'),
              (Icons.currency_rupee_rounded, 'UPI, Cards & Bank', 'Indian & International payment support.'),
              (Icons.support_agent_rounded, 'Official SHAMIIT Support', 'LLPIN: ABZ-3395 • Verified LLP'),
            ],
          ),
          Container(
            width: double.infinity,
            color: Colors.white,
            padding: EdgeInsets.symmetric(horizontal: isWide ? 40 : 18, vertical: 54),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1320),
                child: _submittedOrder != null
                    ? _buildOrderConfirmation(_submittedOrder!)
                    : (cart.items.isEmpty
                        ? _buildEmptyCart(context)
                        : (isWide
                            ? Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(flex: 6, child: _buildCartItems(cart)),
                                  const SizedBox(width: 28),
                                  Expanded(flex: 5, child: _buildCheckoutForm(cart)),
                                ],
                              )
                            : Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  _buildCartItems(cart),
                                  const SizedBox(height: 24),
                                  _buildCheckoutForm(cart),
                                ],
                              ))),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyCart(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(42),
      decoration: BoxDecoration(
        color: ShamiitPalette.softBg,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: ShamiitPalette.borderLight),
      ),
      child: Column(
        children: [
          Container(
            width: 68,
            height: 68,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(18),
            ),
            child: const Icon(Icons.shopping_cart_outlined,
                size: 34, color: ShamiitPalette.violet),
          ),
          const SizedBox(height: 16),
          Text('Your software cart is empty',
              style: ShamiitPalette.serif(fontSize: 26, color: ShamiitPalette.ink)),
          const SizedBox(height: 8),
          Text(
            'Explore lifetime software activation keys for Apna School, Apni Coaching, and Meri Gym in the official SHAMIIT store.',
            textAlign: TextAlign.center,
            style: ShamiitPalette.sans(fontSize: 14, color: ShamiitPalette.inkMuted),
          ),
          const SizedBox(height: 22),
          ShamiitGradientButton(
            label: 'Visit Software Store',
            route: '/shop',
            onPressed: () => context.go('/shop'),
          ),
        ],
      ),
    );
  }

  Widget _buildOrderConfirmation(Map<String, dynamic> order) {
    final orderRef = '${order['order_ref'] ?? 'SHM-ORD'}';
    final sub = (order['subtotal_inr'] as num?)?.toDouble() ?? 0;
    return Container(
      padding: const EdgeInsets.all(32),
      decoration: BoxDecoration(
        color: const Color(0xFFECFDF5),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: const Color(0xFF10B981).withValues(alpha: 0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.verified_rounded, color: Color(0xFF059669), size: 32),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  'License Order Submitted — $orderRef',
                  style: ShamiitPalette.serif(
                      fontSize: 28, color: const Color(0xFF065F46)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            '${order['message'] ?? 'Your order has been logged cleanly.'}',
            style: ShamiitPalette.sans(
                fontSize: 15, color: ShamiitPalette.ink, height: 1.55),
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Order Reference: $orderRef',
                    style: ShamiitPalette.sans(
                        fontSize: 14, fontWeight: FontWeight.w800)),
                Text('Customer Email: ${order['customer_email'] ?? ''}',
                    style: ShamiitPalette.sans(fontSize: 13.5)),
                Text('Verified Total: ${_formatInr(sub)}',
                    style: ShamiitPalette.sans(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w800,
                        color: ShamiitPalette.violet)),
              ],
            ),
          ),
          const SizedBox(height: 16),
          if (_smartCollectVa != null &&
              '${_smartCollectVa?['account_number'] ?? ''}'.isNotEmpty) ...[
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: const Color(0xFFECFDF5),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFF10B981)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Razorpay Smart Collect Virtual Bank Account (RTGS / NEFT / IMPS)',
                      style: ShamiitPalette.sans(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w800,
                          color: const Color(0xFF065F46))),
                  const SizedBox(height: 6),
                  Text('Account Number: ${_smartCollectVa?['account_number'] ?? ''}',
                      style: ShamiitPalette.sans(fontSize: 13, fontWeight: FontWeight.w700)),
                  Text('IFSC Code: ${_smartCollectVa?['ifsc'] ?? ''}',
                      style: ShamiitPalette.sans(fontSize: 13, fontWeight: FontWeight.w700)),
                  Text('Bank: ${_smartCollectVa?['bank_name'] ?? ''}',
                      style: ShamiitPalette.sans(fontSize: 13)),
                  if ('${_smartCollectVa?['vpa'] ?? ''}'.isNotEmpty)
                    Text('Virtual UPI: ${_smartCollectVa?['vpa']}',
                        style: ShamiitPalette.sans(fontSize: 13)),
                ],
              ),
            ),
            const SizedBox(height: 14),
          ],
          Wrap(
            spacing: 12,
            runSpacing: 10,
            children: [
              if ('${order['status'] ?? ''}'.toLowerCase() != 'paid') ...[
                ElevatedButton.icon(
                  onPressed: _payingOnline ? null : () => _payOrderOnline(order),
                  icon: const Icon(Icons.payment_rounded, size: 17),
                  label: Text(
                    _payingOnline ? 'Opening Razorpay...' : 'Pay Now Online (UPI / Cards)',
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: _payingOnline ? null : () => _generateSmartCollectVa(order),
                  icon: const Icon(Icons.account_balance_rounded, size: 17),
                  label: const Text('RTGS / NEFT Virtual Account'),
                ),
              ],
              ShamiitGradientButton(
                label: 'Return to Store',
                route: '/shop',
                onPressed: () => context.go('/shop'),
              ),
              OutlinedButton(
                onPressed: () => context.go('/products'),
                child: const Text('Explore All Products'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildCartItems(CartState cart) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Selected Licenses (${cart.totalCount})',
            style: ShamiitPalette.serif(fontSize: 28, color: ShamiitPalette.ink)),
        const SizedBox(height: 16),
        ...cart.items.map((item) => Container(
              margin: const EdgeInsets.only(bottom: 14),
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: ShamiitPalette.softBg,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: ShamiitPalette.borderLight),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: SizedBox(
                      width: 88,
                      height: 68,
                      child: _shopProductThumb(item.imageUrl, item.productKey),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(item.title,
                            style: ShamiitPalette.sans(
                                fontSize: 15.5,
                                fontWeight: FontWeight.w800,
                                color: ShamiitPalette.ink)),
                        Text('SKU: ${item.sku} • ${item.edition}',
                            style: ShamiitPalette.sans(
                                fontSize: 12, color: ShamiitPalette.inkMuted)),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 12,
                          runSpacing: 8,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Container(
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                    color: ShamiitPalette.borderLight),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    visualDensity: VisualDensity.compact,
                                    onPressed: () => ref
                                        .read(cartProvider.notifier)
                                        .updateQty(item.sku, item.quantity - 1),
                                    icon: const Icon(Icons.remove_rounded, size: 16),
                                  ),
                                  Text('${item.quantity}',
                                      style: ShamiitPalette.sans(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w700)),
                                  IconButton(
                                    visualDensity: VisualDensity.compact,
                                    onPressed: () => ref
                                        .read(cartProvider.notifier)
                                        .updateQty(item.sku, item.quantity + 1),
                                    icon: const Icon(Icons.add_rounded, size: 16),
                                  ),
                                ],
                              ),
                            ),
                            Text(
                              _formatInr(item.salePriceInr * item.quantity),
                              style: ShamiitPalette.sans(
                                  fontSize: 17,
                                  fontWeight: FontWeight.w800,
                                  color: ShamiitPalette.violet),
                            ),
                            TextButton.icon(
                              onPressed: () => ref
                                  .read(cartProvider.notifier)
                                  .removeSku(item.sku),
                              icon: const Icon(Icons.delete_outline_rounded,
                                  size: 16, color: Colors.redAccent),
                              label: const Text('Remove',
                                  style: TextStyle(color: Colors.redAccent)),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            )),
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: ShamiitPalette.violet.withValues(alpha: 0.25)),
          ),
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('Regular Value',
                      style: ShamiitPalette.sans(
                          fontSize: 13.5, color: ShamiitPalette.inkMuted)),
                  Text(_formatInr(cart.regularTotalInr),
                      style: ShamiitPalette.sans(
                          fontSize: 13.5,
                          color: ShamiitPalette.inkMuted,
                          decoration: TextDecoration.lineThrough)),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('Offer Savings',
                      style: ShamiitPalette.sans(
                          fontSize: 13.5, color: const Color(0xFF059669))),
                  Text('-${_formatInr(cart.savingsInr)}',
                      style: ShamiitPalette.sans(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFF059669))),
                ],
              ),
              const Divider(height: 20),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('Total Payable (One-Time)',
                      style: ShamiitPalette.sans(
                          fontSize: 16, fontWeight: FontWeight.w800)),
                  Text(_formatInr(cart.subtotalInr),
                      style: ShamiitPalette.sans(
                          fontSize: 22,
                          fontWeight: FontWeight.w800,
                          color: ShamiitPalette.ink)),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildCheckoutForm(CartState cart) {
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: ShamiitPalette.softBg,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: ShamiitPalette.borderLight),
      ),
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('License Billing Details',
                style: ShamiitPalette.serif(
                    fontSize: 24, color: ShamiitPalette.ink)),
            const SizedBox(height: 6),
            Text(
              'Enter customer/institution contact details for your downloadable PDF License Certificate and unique product activation key.',
              style: ShamiitPalette.sans(
                  fontSize: 12.8, color: ShamiitPalette.inkMuted),
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _nameCtrl,
              decoration: const InputDecoration(
                  labelText: 'Full Name *', filled: true, fillColor: Colors.white),
              validator: (v) =>
                  (v == null || v.trim().length < 2) ? 'Enter your full name' : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _emailCtrl,
              decoration: const InputDecoration(
                  labelText: 'Email Address (for Key PDF) *',
                  filled: true,
                  fillColor: Colors.white),
              validator: (v) =>
                  (v == null || !v.contains('@')) ? 'Enter a valid email' : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _phoneCtrl,
              decoration: const InputDecoration(
                  labelText: 'Phone / WhatsApp *',
                  filled: true,
                  fillColor: Colors.white),
              validator: (v) =>
                  (v == null || v.trim().length < 6) ? 'Enter phone number' : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _orgCtrl,
              decoration: const InputDecoration(
                  labelText: 'School / Gym / Coaching / Company Name',
                  filled: true,
                  fillColor: Colors.white),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    controller: _cityCtrl,
                    decoration: const InputDecoration(
                        labelText: 'City', filled: true, fillColor: Colors.white),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: AppSearchableDropdownFormField<String>.fromMenuItems(
                    initialValue: _countries.contains(_country) ? _country : _countries.first,
                    decoration: const InputDecoration(
                        labelText: 'Country',
                        filled: true,
                        fillColor: Colors.white),
                    items: _countries
                        .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                        .toList(),
                    onChanged: (v) => setState(() => _country = v ?? _countries.first),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            AppSearchableDropdownFormField<String>.fromMenuItems(
              initialValue: _paymentPrefs.contains(_paymentPref) ? _paymentPref : _paymentPrefs.first,
              decoration: const InputDecoration(
                  labelText: 'Preferred Payment Mode',
                  filled: true,
                  fillColor: Colors.white),
              items: _paymentPrefs
                  .map((p) => DropdownMenuItem(value: p, child: Text(p)))
                  .toList(),
              onChanged: (v) =>
                  setState(() => _paymentPref = v ?? _paymentPrefs.first),
            ),
            if ((_gatewayMeta['allow_customer_gateway_choice'] == true) &&
                (((_gatewayMeta['ordered_gateways'] ?? _gatewayMeta['gateways']) as List?)?.length ?? 0) > 1 &&
                !_paymentPref.toLowerCase().contains('neft')) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  ChoiceChip(
                    label: Text(
                      'Auto (${_gatewayMeta['active_primary'] ?? 'Priority #1'})',
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                    ),
                    selected: _preferredGateway == 'AUTO',
                    onSelected: (_) => setState(() => _preferredGateway = 'AUTO'),
                  ),
                  for (final gw in (((_gatewayMeta['ordered_gateways'] ?? _gatewayMeta['gateways']) as List?) ?? []).whereType<Map>())
                    if (gw['enabled'] == true)
                      ChoiceChip(
                        label: Text(
                          '${gw['label'] ?? gw['provider']}',
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                        ),
                        selected: _preferredGateway == '${gw['provider']}',
                        onSelected: (_) =>
                            setState(() => _preferredGateway = '${gw['provider']}'),
                      ),
                ],
              ),
            ],
            const SizedBox(height: 12),
            TextFormField(
              controller: _notesCtrl,
              maxLines: 2,
              decoration: const InputDecoration(
                  labelText: 'GSTIN / Order Notes (Optional)',
                  filled: true,
                  fillColor: Colors.white),
            ),
            const SizedBox(height: 18),
            ShamiitGradientButton(
              label: _submitting
                  ? 'Confirming Order...'
                  : 'Place License Order (${_formatInr(cart.subtotalInr)})',
              icon: Icons.lock_outline_rounded,
              onPressed: _submitting ? () {} : _submitOrder,
            ),
          ],
        ),
      ),
    );
  }
}
