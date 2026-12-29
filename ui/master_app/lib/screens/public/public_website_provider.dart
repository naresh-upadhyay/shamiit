import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shamiit_core/services/master_api_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'public_preload_helper.dart';

class PublicWebsiteData {
  final bool loaded;
  final Map<String, dynamic> globalSettings;
  final Map<String, dynamic> headerSettings;
  final Map<String, dynamic> footerSettings;
  final Map<String, dynamic> bookingSettings;
  final Map<String, dynamic> careersSettings;
  final Map<String, Map<String, dynamic>> pagesByKey;
  final List<Map<String, dynamic>> products;
  final List<Map<String, dynamic>> services;
  final List<Map<String, dynamic>> industries;
  final List<Map<String, dynamic>> portfolio;
  final List<Map<String, dynamic>> faqs;
  final List<Map<String, dynamic>> blogs;
  final List<Map<String, dynamic>> legalDocs;
  final List<Map<String, dynamic>> testimonials;
  final List<Map<String, dynamic>> shopItems;
  final Map<String, dynamic> stats;
  final List<Map<String, dynamic>> plans;

  const PublicWebsiteData({
    this.loaded = false,
    this.globalSettings = const {},
    this.headerSettings = const {},
    this.footerSettings = const {},
    this.bookingSettings = const {},
    this.careersSettings = const {},
    this.pagesByKey = const {},
    this.products = const [],
    this.services = const [],
    this.industries = const [],
    this.portfolio = const [],
    this.faqs = const [],
    this.blogs = const [],
    this.legalDocs = const [],
    this.testimonials = const [],
    this.shopItems = const [],
    this.stats = const {},
    this.plans = const [],
  });

  Map<String, dynamic> page(String key) => pagesByKey[key] ?? const {};

  Map<String, dynamic> sectionsFor(String pageKey) {
    final p = page(pageKey);
    final raw = p['sections_json'];
    return raw is Map ? Map<String, dynamic>.from(raw) : const {};
  }

  String sectionText(String pageKey, String key, String fallback) {
    final val = sectionsFor(pageKey)[key];
    if (val == null) return fallback;
    final s = '$val'.trim();
    return s.isEmpty ? fallback : s;
  }

  Map<String, dynamic>? bannerFor(String pageKey) {
    final secBanner = sectionsFor(pageKey)['cta_banner'];
    final defBanner = footerSettings['default_cta_banner'];
    if (secBanner is Map) {
      return {
        if (defBanner is Map) ...Map<String, dynamic>.from(defBanner),
        ...Map<String, dynamic>.from(secBanner),
      };
    }
    return defBanner is Map ? Map<String, dynamic>.from(defBanner) : null;
  }

  bool isProductPurchasable(Map<String, dynamic> p) {
    if (p['is_purchasable'] == true) return true;
    final cg = '${p['catalog_group'] ?? ''}'.toLowerCase();
    if (cg == 'store') return true;
    final pk = '${p['product_key'] ?? ''}'.toLowerCase();
    return shopItemsForProduct(pk).isNotEmpty;
  }

  List<Map<String, dynamic>> get purchasableProducts =>
      products.where(isProductPurchasable).toList();

  List<Map<String, dynamic>> get dedicatedPlatformProducts => products
      .where((p) =>
          !isProductPurchasable(p) &&
          '${p['catalog_group'] ?? p['tier'] ?? ''}'.toLowerCase() != 'pipeline')
      .toList();

  List<Map<String, dynamic>> get pipelineProducts => products
      .where((p) =>
          '${p['catalog_group'] ?? ''}'.toLowerCase() == 'pipeline' ||
          '${p['tier'] ?? ''}'.toLowerCase() == 'pipeline')
      .toList();

  Map<String, dynamic>? blogBySlug(String slug) {
    final clean = Uri.decodeComponent(slug).replaceAll('/', '').trim().toLowerCase();
    final rsClean = clean.replaceAll('₹', 'rs-');
    for (final b in blogs) {
      final bSlug = '${b['slug'] ?? ''}'.toLowerCase();
      final bKey = '${b['post_key'] ?? ''}'.toLowerCase();
      final leg = '${b['legacy_path'] ?? ''}'.replaceAll('/', '').toLowerCase();
      if (bSlug == clean || bSlug == rsClean || bKey == clean || leg == clean) {
        return b;
      }
    }
    return null;
  }

  Map<String, dynamic>? legalByKey(String docKey) {
    final clean = docKey.replaceAll('/', '').trim().toLowerCase();
    for (final d in legalDocs) {
      if ('${d['doc_key'] ?? ''}'.toLowerCase() == clean ||
          '${d['slug'] ?? ''}'.toLowerCase() == clean) {
        return d;
      }
    }
    return null;
  }

  Map<String, dynamic>? shopItemBySlugOrSku(String slugOrSku) {
    final clean = slugOrSku.replaceAll('/', '').trim().toLowerCase();
    for (final s in shopItems) {
      if ('${s['slug'] ?? ''}'.toLowerCase() == clean ||
          '${s['sku'] ?? ''}'.toLowerCase() == clean) {
        return s;
      }
    }
    return null;
  }

  List<Map<String, dynamic>> shopItemsForProduct(String productKey) {
    final pk = productKey.toLowerCase();
    return shopItems
        .where((s) => '${s['product_key'] ?? ''}'.toLowerCase() == pk)
        .toList();
  }

  static String _firstNonEmpty(List<dynamic> candidates, String fallback) {
    for (final c in candidates) {
      final s = '${c ?? ''}'.trim();
      if (s.isNotEmpty) return s;
    }
    return fallback;
  }

  String get contactEmail => _firstNonEmpty(
        [footerSettings['email'], globalSettings['email']],
        'info@shamiit.com',
      );

  String get contactPhone => _firstNonEmpty(
        [
          footerSettings['phone'],
          globalSettings['phone_display'],
          globalSettings['phone'],
        ],
        '+91 95484 50539',
      );

  String get contactPhoneHref =>
      'tel:${contactPhone.replaceAll(RegExp(r'[^0-9+]'), '')}';

  String get whatsappHref {
    final direct = '${globalSettings['whatsapp_href'] ?? ''}'.trim();
    if (direct.isNotEmpty) return direct;
    final lists = [footerSettings['socials'], globalSettings['socials']];
    for (final rawList in lists) {
      if (rawList is List) {
        for (final item in rawList) {
          if (item is Map) {
            final iconOrName =
                '${item['icon'] ?? item['name'] ?? ''}'.toLowerCase();
            final href = '${item['href'] ?? ''}'.trim();
            if (iconOrName.contains('whatsapp') && href.isNotEmpty) {
              return href;
            }
          }
        }
      }
    }
    final digits = contactPhone.replaceAll(RegExp(r'[^0-9]'), '');
    return 'https://wa.me/${digits.isNotEmpty ? digits : '919548450539'}';
  }

  String get companyLegalName => _firstNonEmpty(
        [
          footerSettings['legal_name'],
          headerSettings['legal_subtitle'],
          globalSettings['legal_name'],
        ],
        'Shami Innovation and Technologies LLP',
      );

  String get llpinCode => _firstNonEmpty([globalSettings['llpin']], 'ABZ-3395');

  String get locationFull => _firstNonEmpty(
        [
          footerSettings['location'],
          globalSettings['location_full'],
          globalSettings['location'],
        ],
        'Greater Noida, Uttar Pradesh, India',
      );
}

class PublicWebsiteNotifier extends StateNotifier<PublicWebsiteData> {
  static const _kCacheKey = 'shamiit_public_website_cache_v1';
  static const _kCacheTsKey = 'shamiit_public_website_cache_ts_v1';
  static const _kCacheFreshWindowMs = 60 * 1000;

  PublicWebsiteNotifier() : super(const PublicWebsiteData()) {
    _initAndLoad();
  }

  bool _hasFullContent = false;
  bool _networkLoaded = false;
  Future<void>? _fullLoadInFlight;

  Future<void> _initAndLoad() async {
    final isFreshCache = await _hydrateFromCache();
    if (isFreshCache) {
      // Cache was populated within the freshness window; still consume any preload silently if available.
      unawaited(_consumePreloadIfAvailable());
      return;
    }
    await load();
  }

  Future<void> _consumePreloadIfAvailable() async {
    try {
      final preBoot = await takePreloadedJson('bootstrapLite');
      final preOv = await takePreloadedJson('overview');
      if (preBoot != null || preOv != null) {
        final boot = (preBoot?['data'] as Map<String, dynamic>?) ?? {};
        final ov = (preOv?['data'] as Map<String, dynamic>?) ?? {};
        if (boot.isNotEmpty || ov.isNotEmpty) {
          _networkLoaded = true;
          _applyPayload(boot, ov);
          await _persistCache(boot, ov);
        }
      }
    } catch (_) {}
  }

  Future<bool> _hydrateFromCache() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_kCacheKey);
      if (raw == null || raw.isEmpty || state.loaded) return false;
      final parsed = jsonDecode(raw);
      if (parsed is Map<String, dynamic>) {
        final boot = (parsed['boot'] as Map<String, dynamic>?) ?? {};
        final ov = (parsed['ov'] as Map<String, dynamic>?) ?? {};
        _hasFullContent = parsed['full'] == true;
        _applyPayload(boot, ov);
        final ts = prefs.getInt(_kCacheTsKey) ?? 0;
        final ageMs = DateTime.now().millisecondsSinceEpoch - ts;
        return ts > 0 && ageMs >= 0 && ageMs < _kCacheFreshWindowMs;
      }
    } catch (_) {}
    return false;
  }

  Future<void> _persistCache(
    Map<String, dynamic> boot,
    Map<String, dynamic> ov, {
    bool isFull = false,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await Future.wait([
        prefs.setString(
          _kCacheKey,
          jsonEncode({'boot': boot, 'ov': ov, 'full': isFull}),
        ),
        prefs.setInt(_kCacheTsKey, DateTime.now().millisecondsSinceEpoch),
      ]);
    } catch (_) {}
  }

  void _applyPayload(Map<String, dynamic> boot, Map<String, dynamic> ov) {
    final settings =
        Map<String, dynamic>.from(boot['settings'] as Map? ?? {});

    final pagesMap = <String, Map<String, dynamic>>{};
    for (final raw in (boot['pages'] as List<dynamic>? ?? [])) {
      if (raw is Map && raw['page_key'] != null) {
        pagesMap['${raw['page_key']}'] = Map<String, dynamic>.from(raw);
      }
    }

    List<Map<String, dynamic>> listOf(dynamic v) =>
        (v as List<dynamic>? ?? [])
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();

    state = PublicWebsiteData(
      loaded: true,
      globalSettings:
          Map<String, dynamic>.from(settings['global'] as Map? ?? {}),
      headerSettings:
          Map<String, dynamic>.from(settings['header'] as Map? ?? {}),
      footerSettings:
          Map<String, dynamic>.from(settings['footer'] as Map? ?? {}),
      bookingSettings:
          Map<String, dynamic>.from(settings['booking'] as Map? ?? {}),
      careersSettings:
          Map<String, dynamic>.from(settings['careers'] as Map? ?? {}),
      pagesByKey: pagesMap,
      products: listOf(boot['products']),
      services: listOf(boot['services']),
      industries: listOf(boot['industries']),
      portfolio: listOf(boot['portfolio']),
      faqs: listOf(boot['faqs']),
      blogs: listOf(boot['blogs']),
      legalDocs: listOf(boot['legal_docs']),
      testimonials: listOf(boot['testimonials']),
      shopItems: listOf(boot['shop_items']),
      stats: Map<String, dynamic>.from(ov['stats'] as Map? ?? {}),
      plans: listOf(ov['plans']),
    );
  }

  Future<void> load({bool force = false}) => _loadInternal(force: force);

  Future<void> _loadInternal({bool force = false, bool full = false}) async {
    if (_networkLoaded && !force && (!full || _hasFullContent)) return;
    try {
      Map<String, dynamic>? preBoot;
      Map<String, dynamic>? preOv;
      if (!force && !full) {
        final pre = await Future.wait([
          takePreloadedJson('bootstrapLite'),
          takePreloadedJson('overview'),
        ]);
        preBoot = pre[0];
        preOv = pre[1];
      }

      final bootPath = full
          ? '/api/public/website/bootstrap'
          : '/api/public/website/bootstrap?lite=1';
      final results = await Future.wait([
        preBoot != null
            ? Future.value(preBoot)
            : MasterApiService()
                .get(bootPath, includeAuth: false)
                .catchError((_) => <String, dynamic>{}),
        preOv != null
            ? Future.value(preOv)
            : MasterApiService()
                .get('/api/public/overview', includeAuth: false)
                .catchError((_) => <String, dynamic>{}),
      ]);

      final boot = (results[0]['data'] as Map<String, dynamic>?) ?? {};
      final ov = (results[1]['data'] as Map<String, dynamic>?) ?? {};
      if (boot.isNotEmpty || ov.isNotEmpty) {
        _networkLoaded = true;
        if (full) _hasFullContent = true;
        _applyPayload(boot, ov);
        unawaited(_persistCache(boot, ov, isFull: full || _hasFullContent));
      } else if (!state.loaded) {
        state = const PublicWebsiteData(loaded: true);
      }
    } catch (_) {
      if (!state.loaded) {
        state = const PublicWebsiteData(loaded: true);
      }
    }
  }

  /// Lazily ensures full markdown bodies (`blogs[*].content_md`, `legal_docs[*].content_md`)
  /// are fetched when opening a blog detail or legal policy route.
  Future<void> ensureFullLoaded() {
    if (_hasFullContent) return Future.value();
    _fullLoadInFlight ??= _loadInternal(force: true, full: true).whenComplete(() {
      _fullLoadInFlight = null;
    });
    return _fullLoadInFlight!;
  }

  Future<void> refresh() => _loadInternal(force: true, full: _hasFullContent);
}

final publicWebsiteProvider =
    StateNotifierProvider<PublicWebsiteNotifier, PublicWebsiteData>(
  (_) => PublicWebsiteNotifier(),
);

// ---------------------------------------------------------------------------
// Persistent Interactive Software Store Cart Provider
// ---------------------------------------------------------------------------

class CartLineItem {
  final String sku;
  final String slug;
  final String productKey;
  final String title;
  final String edition;
  final double regularPriceInr;
  final double salePriceInr;
  final String? imageUrl;
  final int quantity;

  const CartLineItem({
    required this.sku,
    required this.slug,
    required this.productKey,
    required this.title,
    required this.edition,
    required this.regularPriceInr,
    required this.salePriceInr,
    this.imageUrl,
    this.quantity = 1,
  });

  CartLineItem copyWith({int? quantity}) => CartLineItem(
        sku: sku,
        slug: slug,
        productKey: productKey,
        title: title,
        edition: edition,
        regularPriceInr: regularPriceInr,
        salePriceInr: salePriceInr,
        imageUrl: imageUrl,
        quantity: quantity ?? this.quantity,
      );

  Map<String, dynamic> toJson() => {
        'sku': sku,
        'slug': slug,
        'product_key': productKey,
        'title': title,
        'edition': edition,
        'regular_price_inr': regularPriceInr,
        'sale_price_inr': salePriceInr,
        'image_url': imageUrl,
        'quantity': quantity,
      };

  factory CartLineItem.fromMap(Map<String, dynamic> m) {
    double numVal(dynamic v) {
      if (v is num) return v.toDouble();
      return double.tryParse('$v') ?? 0;
    }

    return CartLineItem(
      sku: '${m['sku'] ?? ''}',
      slug: '${m['slug'] ?? ''}',
      productKey: '${m['product_key'] ?? ''}',
      title: '${m['title'] ?? ''}',
      edition: '${m['edition'] ?? 'India Edition'}',
      regularPriceInr: numVal(m['regular_price_inr']),
      salePriceInr: numVal(m['sale_price_inr']),
      imageUrl: m['image_url']?.toString(),
      quantity: (m['quantity'] is num)
          ? (m['quantity'] as num).toInt().clamp(1, 50)
          : 1,
    );
  }
}

class CartState {
  final List<CartLineItem> items;
  final bool hydrated;

  const CartState({this.items = const [], this.hydrated = false});

  int get totalCount => items.fold(0, (sum, e) => sum + e.quantity);

  double get subtotalInr =>
      items.fold(0.0, (sum, e) => sum + (e.salePriceInr * e.quantity));

  double get regularTotalInr =>
      items.fold(0.0, (sum, e) => sum + (e.regularPriceInr * e.quantity));

  double get savingsInr => (regularTotalInr - subtotalInr).clamp(0.0, 9999999.0);
}

class CartNotifier extends StateNotifier<CartState> {
  static const _storageKey = 'shamiit_software_cart_v1';

  CartNotifier() : super(const CartState()) {
    _hydrate();
  }

  Future<void> _hydrate() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_storageKey);
      if (raw != null && raw.trim().isNotEmpty) {
        final decoded = jsonDecode(raw) as List<dynamic>;
        final loaded = decoded
            .whereType<Map>()
            .map((e) => CartLineItem.fromMap(Map<String, dynamic>.from(e)))
            .where((e) => e.sku.isNotEmpty)
            .toList();
        state = CartState(items: loaded, hydrated: true);
        return;
      }
    } catch (_) {}
    state = const CartState(items: [], hydrated: true);
  }

  Future<void> _persist(List<CartLineItem> next) async {
    state = CartState(items: next, hydrated: true);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
          _storageKey, jsonEncode(next.map((e) => e.toJson()).toList()));
    } catch (_) {}
  }

  Future<void> addShopItem(Map<String, dynamic> shopItem, {int qty = 1}) async {
    final item = CartLineItem.fromMap(shopItem);
    if (item.sku.isEmpty) return;
    final existingIdx = state.items.indexWhere((e) => e.sku == item.sku);
    final next = List<CartLineItem>.from(state.items);
    if (existingIdx >= 0) {
      final cur = next[existingIdx];
      next[existingIdx] = cur.copyWith(quantity: (cur.quantity + qty).clamp(1, 50));
    } else {
      next.add(item.copyWith(quantity: qty.clamp(1, 50)));
    }
    await _persist(next);
  }

  Future<void> updateQty(String sku, int qty) async {
    final next = <CartLineItem>[];
    for (final e in state.items) {
      if (e.sku == sku) {
        if (qty > 0) next.add(e.copyWith(quantity: qty.clamp(1, 50)));
      } else {
        next.add(e);
      }
    }
    await _persist(next);
  }

  Future<void> removeSku(String sku) async {
    final next = state.items.where((e) => e.sku != sku).toList();
    await _persist(next);
  }

  Future<void> clear() async {
    await _persist([]);
  }
}

final cartProvider = StateNotifierProvider<CartNotifier, CartState>(
  (_) => CartNotifier(),
);
