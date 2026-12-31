import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shamiit_core/shamiit_core.dart';

import '../../screens/public/public_website_provider.dart';
import '../platform_providers.dart';
import 'platform_blog_studio_panel.dart';
import 'platform_website_cms_editors.dart';

/// Enterprise Website CMS, Header/Footer Studio, Store SKUs, Bookings,
/// Project Leads, Careers Control & SEO Studio.
/// Connects directly to `/api/platform/website/*` (Supabase PostgreSQL).
class PlatformWebsiteStudioScreen extends ConsumerStatefulWidget {
  final int initialTab;
  const PlatformWebsiteStudioScreen({super.key, this.initialTab = 0});

  @override
  ConsumerState<PlatformWebsiteStudioScreen> createState() =>
      _PlatformWebsiteStudioScreenState();
}

class _PlatformWebsiteStudioScreenState
    extends ConsumerState<PlatformWebsiteStudioScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabCtrl;
  StreamSubscription<TabSyncEvent>? _tabSyncSub;
  bool _loading = true;
  bool _saving = false;
  bool _purgingCache = false;
  Map<String, dynamic> _cacheStatus = {};
  String? _error;

  String _productFilter = 'all';
  String _pagesViewMode = 'grid'; // grid | cards
  String _productsViewMode = 'grid'; // grid | cards
  int _storeSubView = 0; // 0: SKUs, 1: License Orders
  String _storeViewMode = 'grid'; // grid | cards
  int _servicesSubView = 0; // 0: Services, 1: Industries, 2: Portfolio
  String _servicesViewMode = 'grid'; // grid | cards

  List<Map<String, dynamic>> _pages = [];
  List<Map<String, dynamic>> _settings = [];
  List<Map<String, dynamic>> _products = [];
  List<Map<String, dynamic>> _services = [];
  List<Map<String, dynamic>> _industries = [];
  List<Map<String, dynamic>> _portfolio = [];
  List<Map<String, dynamic>> _faqs = [];
  List<Map<String, dynamic>> _testimonials = [];
  List<Map<String, dynamic>> _redirects = [];
  List<Map<String, dynamic>> _enquiries = [];
  List<Map<String, dynamic>> _bookings = [];
  List<Map<String, dynamic>> _blogs = [];
  Map<String, dynamic> _blogCommentsSummary = {};
  List<Map<String, dynamic>> _legalDocs = [];
  List<Map<String, dynamic>> _shopItems = [];
  List<Map<String, dynamic>> _shopOrders = [];
  Map<String, dynamic> _careersSummary = {};

  static const _websiteTabKeys = [
    'platform.website.tab.header_footer.view',
    'platform.website.tab.pages.view',
    'platform.website.tab.products.view',
    'platform.website.tab.store.view',
    'platform.website.tab.services.view',
    'platform.website.tab.blogs_legal_faqs.view',
    'platform.website.tab.bookings.view',
    'platform.website.tab.enquiries.view',
    'platform.website.tab.careers.view',
    'platform.website.tab.seo_redirects.view',
  ];

  bool _canViewWebsiteTab(int idx) {
    if (idx < 0 || idx >= _websiteTabKeys.length) return false;
    return ref.read(platformAuthProvider).canViewTab(_websiteTabKeys[idx]);
  }

  List<int> _visibleWebsiteTabs() => [
        for (int i = 0; i < _websiteTabKeys.length; i++)
          if (_canViewWebsiteTab(i)) i,
      ];

  int _resolveWebsiteTab(int preferred) {
    final clamped = preferred.clamp(0, 9);
    if (_canViewWebsiteTab(clamped)) return clamped;
    final visible = _visibleWebsiteTabs();
    return visible.isNotEmpty ? visible.first : clamped;
  }

  bool get _canCreateWebsite =>
      ref.read(platformAuthProvider).canCreateModule('website');
  bool get _canUpdateWebsite =>
      ref.read(platformAuthProvider).canUpdateModule('website');
  bool get _canDeleteWebsite =>
      ref.read(platformAuthProvider).canDeleteModule('website');

  @override
  void initState() {
    super.initState();
    final startTab = _resolveWebsiteTab(widget.initialTab);
    _tabCtrl = TabController(
      length: 10,
      vsync: this,
      initialIndex: startTab,
    );
    if (startTab != widget.initialTab) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        syncAdminTabUrl('/platform/website', startTab);
        final router = GoRouter.maybeOf(context);
        final target = '/platform/website?tab=$startTab';
        if (router != null &&
            GoRouterState.of(context).uri.toString() != target) {
          router.go(target);
        }
      });
    }
    _tabCtrl.addListener(() {
      if (!_tabCtrl.indexIsChanging) {
        final idx = _tabCtrl.index;
        syncAdminTabUrl('/platform/website', idx);
        if (mounted) {
          final router = GoRouter.maybeOf(context);
          final target = '/platform/website?tab=$idx';
          if (router != null &&
              GoRouterState.of(context).uri.toString() != target) {
            router.go(target);
          }
        }
      }
    });
    _tabSyncSub = listenTabSyncForPath('/platform/website', (tab) {
      if (!mounted) return;
      final target = _resolveWebsiteTab(tab);
      if (_tabCtrl.index != target) {
        _tabCtrl.animateTo(target);
      }
    });
    _load();
  }

  @override
  void didUpdateWidget(covariant PlatformWebsiteStudioScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialTab != widget.initialTab) {
      final target = _resolveWebsiteTab(widget.initialTab);
      if (_tabCtrl.index != target) {
        _tabCtrl.animateTo(target);
      }
    }
  }

  @override
  void dispose() {
    _tabSyncSub?.cancel();
    _tabCtrl.dispose();
    super.dispose();
  }

  Map<String, dynamic> _settingMap(String key) {
    final row = _settings.firstWhere(
      (s) => s['setting_key'] == key,
      orElse: () => const {'value_json': <String, dynamic>{}},
    );
    final val = row['value_json'];
    return val is Map ? Map<String, dynamic>.from(val) : <String, dynamic>{};
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await SystemLookupService.instance
          .ensureLoaded(platformMode: true)
          .catchError((_) {});
      final results = await Future.wait<dynamic>([
        ApiService().get('/platform/website/overview', useCache: false),
        ApiService()
            .get('/platform/website/cache/status', useCache: false)
            .catchError((_) => <String, dynamic>{}),
      ]);
      final res = Map<String, dynamic>.from(results[0] as Map? ?? {});
      final cacheRes = Map<String, dynamic>.from(results[1] as Map? ?? {});
      final data = Map<String, dynamic>.from(res['data'] as Map? ?? {});
      if (!mounted) return;
      List<Map<String, dynamic>> toList(String k) =>
          (data[k] as List<dynamic>? ?? [])
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList();
      setState(() {
        _pages = toList('pages');
        _settings = toList('settings');
        _products = toList('products');
        _services = toList('services');
        _industries = toList('industries');
        _portfolio = toList('portfolio');
        _faqs = toList('faqs');
        _testimonials = toList('testimonials');
        _redirects = toList('redirects');
        _enquiries = toList('project_enquiries');
        _bookings = toList('meeting_bookings');
        _blogs = toList('blogs');
        _blogCommentsSummary = Map<String, dynamic>.from(
            data['blog_comments_summary'] as Map? ?? {});
        _legalDocs = toList('legal_docs');
        _shopItems = toList('shop_items');
        _shopOrders = toList('shop_orders');
        _careersSummary =
            Map<String, dynamic>.from(data['careers_summary'] as Map? ?? {});
        _cacheStatus =
            Map<String, dynamic>.from(cacheRes['data'] as Map? ?? {});
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  Future<void> _afterMutation(String toastMsg) async {
    if (mounted) showPlatformToast(context, toastMsg);
    await Future.wait([
      _load(),
      ref.read(publicWebsiteProvider.notifier).refresh(),
    ]);
  }

  Future<void> _purgePublicCache() async {
    if (_purgingCache) return;
    setState(() => _purgingCache = true);
    try {
      final res = await ApiService().post('/platform/website/cache/purge', {
        'purge_cloudflare': true,
        'warm_cache': true,
      });
      final d = Map<String, dynamic>.from(res['data'] as Map? ?? {});
      final diskCleared = d['disk_snapshots_cleared'] ?? 0;
      final redisCleared = d['redis_keys_cleared'] ?? 0;
      final warmed = (d['warmed_paths'] as List? ?? []).length;
      final stats = d['stats'];
      if (mounted) {
        if (stats is Map) {
          setState(() => _cacheStatus = Map<String, dynamic>.from(stats));
        }
        showPlatformToast(
          context,
          'Public cache cleared ($diskCleared disk snapshots, $redisCleared Redis keys) & re-warmed $warmed route(s).',
        );
      }
      await ref.read(publicWebsiteProvider.notifier).refresh();
    } catch (e) {
      if (mounted) {
        showPlatformToast(context, 'Cache clear failed: $e', isError: true);
      }
    } finally {
      if (mounted) setState(() => _purgingCache = false);
    }
  }

  Future<void> _saveSetting(
      String key, Map<String, dynamic> valueJson, String desc) async {
    try {
      await ApiService().put('/platform/website/settings/$key', {
        'value_json': valueJson,
        'description': desc,
      });
      await _afterMutation('Updated "$key" configuration in Supabase.');
    } catch (e) {
      if (mounted) showPlatformToast(context, e.toString(), isError: true);
    }
  }

  Future<bool> _confirmDelete(String label) async {
    final res = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Confirm Deletion'),
        content: Text('Delete "$label" permanently from the live website?'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    return res == true;
  }

  // -------------------------------------------------------------------------
  // DIALOG 1: FULL PAGE, SECTIONS (sections_json), CTA BANNER & SEO EDITOR
  // -------------------------------------------------------------------------
  Future<void> _editPageDialog(Map<String, dynamic> page) async {
    final eyebrowCtrl = TextEditingController(text: '${page['eyebrow'] ?? ''}');
    final titleCtrl =
        TextEditingController(text: '${page['hero_title'] ?? ''}');
    final hlCtrl =
        TextEditingController(text: '${page['hero_highlight'] ?? ''}');
    final subCtrl =
        TextEditingController(text: '${page['hero_subtitle'] ?? ''}');
    final cta1Ctrl =
        TextEditingController(text: '${page['primary_cta_label'] ?? ''}');
    final cta1HrefCtrl =
        TextEditingController(text: '${page['primary_cta_href'] ?? ''}');
    final cta2Ctrl =
        TextEditingController(text: '${page['secondary_cta_label'] ?? ''}');
    final cta2HrefCtrl =
        TextEditingController(text: '${page['secondary_cta_href'] ?? ''}');
    final seoTitleCtrl =
        TextEditingController(text: '${page['seo_title'] ?? ''}');
    final seoDescCtrl =
        TextEditingController(text: '${page['seo_description'] ?? ''}');
    final canonCtrl =
        TextEditingController(text: '${page['canonical_path'] ?? ''}');
    bool published = page['is_published'] != false;

    final sectionsRaw = page['sections_json'] is Map
        ? Map<String, dynamic>.from(page['sections_json'] as Map)
        : <String, dynamic>{};
    final bannerRaw = sectionsRaw['cta_banner'] is Map
        ? Map<String, dynamic>.from(sectionsRaw['cta_banner'] as Map)
        : <String, dynamic>{};

    bool showBanner = bannerRaw['show'] != false;
    final banTitleCtrl =
        TextEditingController(text: '${bannerRaw['title'] ?? ''}');
    final banHlCtrl =
        TextEditingController(text: '${bannerRaw['highlight'] ?? ''}');
    final banSubCtrl =
        TextEditingController(text: '${bannerRaw['subtitle'] ?? ''}');
    final banBtnCtrl =
        TextEditingController(text: '${bannerRaw['button_label'] ?? ''}');
    final banRouteCtrl =
        TextEditingController(text: '${bannerRaw['button_route'] ?? ''}');

    final sectionTextCtrls = <String, TextEditingController>{};
    for (final entry in sectionsRaw.entries) {
      if (entry.key == 'cta_banner') continue;
      if (entry.value is! Map && entry.value is! List) {
        sectionTextCtrls[entry.key] =
            TextEditingController(text: '${entry.value ?? ''}');
      }
    }

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text('Configure Page: ${page['nav_label']} (${page['slug']})'),
          content: SizedBox(
            width: 680,
            child: SingleChildScrollView(
              padding: const EdgeInsets.only(top: 10),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('1. Hero Content & CTAs',
                      style: GoogleFonts.outfit(
                          fontSize: 15, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 10),
                  TextField(
                      controller: eyebrowCtrl,
                      decoration:
                          const InputDecoration(labelText: 'Hero Eyebrow')),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                          child: TextField(
                              controller: titleCtrl,
                              decoration: const InputDecoration(
                                  labelText: 'Hero Headline'))),
                      const SizedBox(width: 10),
                      Expanded(
                          child: TextField(
                              controller: hlCtrl,
                              decoration: const InputDecoration(
                                  labelText: 'Gradient Highlight'))),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(
                      controller: subCtrl,
                      maxLines: 2,
                      decoration:
                          const InputDecoration(labelText: 'Hero Subtitle')),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                          child: TextField(
                              controller: cta1Ctrl,
                              decoration: const InputDecoration(
                                  labelText: 'Primary CTA Label'))),
                      const SizedBox(width: 10),
                      Expanded(
                          child: TextField(
                              controller: cta1HrefCtrl,
                              decoration: const InputDecoration(
                                  labelText: 'Primary CTA URL'))),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                          child: TextField(
                              controller: cta2Ctrl,
                              decoration: const InputDecoration(
                                  labelText: 'Secondary CTA Label'))),
                      const SizedBox(width: 10),
                      Expanded(
                          child: TextField(
                              controller: cta2HrefCtrl,
                              decoration: const InputDecoration(
                                  labelText: 'Secondary CTA URL'))),
                    ],
                  ),
                  const Divider(height: 28),
                  Row(
                    children: [
                      Expanded(
                        child: Text('2. Section Copy & Headings',
                            style: GoogleFonts.outfit(
                                fontSize: 15, fontWeight: FontWeight.w800)),
                      ),
                      TextButton.icon(
                        onPressed: () async {
                          final keyInput = TextEditingController();
                          final valInput = TextEditingController();
                          final added = await showDialog<bool>(
                            context: ctx,
                            builder: (c2) => AlertDialog(
                              title: const Text('Add Section Field'),
                              content: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  TextField(
                                      controller: keyInput,
                                      decoration: const InputDecoration(
                                          labelText:
                                              'Section Key (e.g. store_title)')),
                                  const SizedBox(height: 8),
                                  TextField(
                                      controller: valInput,
                                      maxLines: 2,
                                      decoration: const InputDecoration(
                                          labelText: 'Text Value')),
                                ],
                              ),
                              actions: [
                                TextButton(
                                    onPressed: () => Navigator.pop(c2, false),
                                    child: const Text('Cancel')),
                                FilledButton(
                                    onPressed: () => Navigator.pop(c2, true),
                                    child: const Text('Add')),
                              ],
                            ),
                          );
                          if (added == true &&
                              keyInput.text.trim().isNotEmpty) {
                            setD(() {
                              sectionTextCtrls[keyInput.text.trim()] =
                                  TextEditingController(
                                      text: valInput.text.trim());
                            });
                          }
                        },
                        icon: const Icon(Icons.add_rounded, size: 16),
                        label: const Text('Add Field'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (sectionTextCtrls.isEmpty)
                    const Text(
                        'No custom text sections yet — click "Add Field" to customize section titles.',
                        style: TextStyle(fontSize: 12.5, color: Colors.grey))
                  else
                    ...sectionTextCtrls.entries.map((entry) => Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: TextField(
                            controller: entry.value,
                            maxLines: entry.value.text.length > 70 ? 2 : 1,
                            decoration: InputDecoration(
                              labelText: entry.key
                                  .replaceAll('_', ' ')
                                  .toUpperCase(),
                            ),
                          ),
                        )),
                  const Divider(height: 28),
                  Text('3. Page Conversion CTA Banner (Above Footer)',
                      style: GoogleFonts.outfit(
                          fontSize: 15, fontWeight: FontWeight.w800)),
                  AppGradientSwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Show Conversion CTA Banner on this Page'),
                    value: showBanner,
                    onChanged: (v) => setD(() => showBanner = v),
                  ),
                  if (showBanner) ...[
                    Row(
                      children: [
                        Expanded(
                            child: TextField(
                                controller: banTitleCtrl,
                                decoration: const InputDecoration(
                                    labelText: 'Banner Headline'))),
                        const SizedBox(width: 10),
                        Expanded(
                            child: TextField(
                                controller: banHlCtrl,
                                decoration: const InputDecoration(
                                    labelText: 'Gradient Highlight'))),
                      ],
                    ),
                    const SizedBox(height: 8),
                    TextField(
                        controller: banSubCtrl,
                        maxLines: 2,
                        decoration: const InputDecoration(
                            labelText: 'Banner Subtitle')),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                            child: TextField(
                                controller: banBtnCtrl,
                                decoration: const InputDecoration(
                                    labelText: 'Banner Button Label'))),
                        const SizedBox(width: 10),
                        Expanded(
                            child: TextField(
                                controller: banRouteCtrl,
                                decoration: const InputDecoration(
                                    labelText: 'Banner Button URL'))),
                      ],
                    ),
                  ],
                  const Divider(height: 28),
                  Text('4. SEO & Visibility',
                      style: GoogleFonts.outfit(
                          fontSize: 15, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 10),
                  TextField(
                      controller: seoTitleCtrl,
                      decoration: const InputDecoration(
                          labelText: 'SEO Title (<title>)')),
                  const SizedBox(height: 10),
                  TextField(
                      controller: seoDescCtrl,
                      maxLines: 3,
                      decoration: const InputDecoration(
                          labelText: 'SEO Meta Description')),
                  const SizedBox(height: 10),
                  TextField(
                      controller: canonCtrl,
                      decoration:
                          const InputDecoration(labelText: 'Canonical Path')),
                  const SizedBox(height: 8),
                  AppGradientSwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Published & Visible on Public Site'),
                    value: published,
                    onChanged: (v) => setD(() => published = v),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Save Changes')),
          ],
        ),
      ),
    );
    if (saved != true) return;

    final updatedSections = Map<String, dynamic>.from(sectionsRaw);
    for (final e in sectionTextCtrls.entries) {
      updatedSections[e.key] = e.value.text;
    }
    updatedSections['cta_banner'] = {
      'show': showBanner,
      if (banTitleCtrl.text.trim().isNotEmpty) 'title': banTitleCtrl.text,
      if (banHlCtrl.text.trim().isNotEmpty) 'highlight': banHlCtrl.text,
      if (banSubCtrl.text.trim().isNotEmpty)
        'subtitle': banSubCtrl.text.trim(),
      if (banBtnCtrl.text.trim().isNotEmpty)
        'button_label': banBtnCtrl.text.trim(),
      if (banRouteCtrl.text.trim().isNotEmpty)
        'button_route': banRouteCtrl.text.trim(),
    };

    setState(() => _saving = true);
    try {
      await ApiService().put('/platform/website/pages/${page['page_key']}', {
        'eyebrow': eyebrowCtrl.text.trim(),
        'hero_title': titleCtrl.text.trim(),
        'hero_highlight': hlCtrl.text.trim(),
        'hero_subtitle': subCtrl.text.trim(),
        'primary_cta_label': cta1Ctrl.text.trim(),
        'primary_cta_href': cta1HrefCtrl.text.trim(),
        'secondary_cta_label': cta2Ctrl.text.trim(),
        'secondary_cta_href': cta2HrefCtrl.text.trim(),
        'sections_json': updatedSections,
        'seo_title': seoTitleCtrl.text.trim(),
        'seo_description': seoDescCtrl.text.trim(),
        'canonical_path': canonCtrl.text.trim(),
        'is_published': published,
      });
      await _afterMutation('Updated "${page['nav_label']}" in database.');
    } catch (e) {
      if (mounted) showPlatformToast(context, e.toString(), isError: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  // -------------------------------------------------------------------------
  // DIALOG 2: PRODUCT & EXTERNAL PORTAL EDITOR
  // -------------------------------------------------------------------------
  Future<void> _editProductDialog([Map<String, dynamic>? existing]) async {
    final keyCtrl =
        TextEditingController(text: '${existing?['product_key'] ?? ''}');
    final nameCtrl = TextEditingController(text: '${existing?['name'] ?? ''}');
    final catCtrl =
        TextEditingController(text: '${existing?['category'] ?? ''}');
    final hrefCtrl =
        TextEditingController(text: '${existing?['href'] ?? '/products/'}');
    final extUrlCtrl =
        TextEditingController(text: '${existing?['external_url'] ?? ''}');
    final extLblCtrl =
        TextEditingController(text: '${existing?['external_label'] ?? ''}');
    final shortCtrl =
        TextEditingController(text: '${existing?['short_desc'] ?? ''}');
    final fullCtrl =
        TextEditingController(text: '${existing?['full_desc'] ?? ''}');
    String status = '${existing?['status'] ?? 'Live'}';
    String tier = '${existing?['tier'] ?? 'flagship'}';
    String catalogGroup = '${existing?['catalog_group'] ?? 'dedicated_platform'}';
    bool isPurchasable = existing?['is_purchasable'] == true;
    bool active = existing?['is_active'] != false;

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(existing == null
              ? 'Add Website Product / Platform'
              : 'Edit Product: ${existing['name']}'),
          content: SizedBox(
            width: 580,
            child: SingleChildScrollView(
              padding: const EdgeInsets.only(top: 10),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                      controller: keyCtrl,
                      enabled: existing == null,
                      decoration: const InputDecoration(
                          labelText: 'Product Key (slug)')),
                  const SizedBox(height: 10),
                  TextField(
                      controller: nameCtrl,
                      decoration:
                          const InputDecoration(labelText: 'Product Name')),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                          child: TextField(
                              controller: catCtrl,
                              decoration: const InputDecoration(
                                  labelText: 'Category'))),
                      const SizedBox(width: 10),
                      Expanded(
                        child: AppSearchableDropdownFormField<String>.fromMenuItems(
                          initialValue: status,
                          decoration:
                              const InputDecoration(labelText: 'Status'),
                          items: SystemLookupService.instance
                              .cachedLabels(
                                'PRODUCT_STATUS',
                                platformMode: true,
                              )
                              .map((s) =>
                                  DropdownMenuItem(value: s, child: Text(s)))
                              .toList(),
                          onChanged: (v) => setD(() => status = v ?? status),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: AppSearchableDropdownFormField<String>.fromMenuItems(
                          initialValue: catalogGroup,
                          decoration:
                              const InputDecoration(labelText: 'Catalog Group'),
                          items: SystemLookupService.instance
                              .cachedOptions('CATALOG_GROUP', platformMode: true)
                              .map((o) => DropdownMenuItem(
                                    value: o.code,
                                    child: Text(o.label),
                                  ))
                              .toList(),
                          onChanged: (v) => setD(() {
                            catalogGroup = v ?? catalogGroup;
                            if (catalogGroup == 'store') isPurchasable = true;
                            if (catalogGroup == 'pipeline') {
                              isPurchasable = false;
                              tier = 'pipeline';
                            } else {
                              tier = 'flagship';
                            }
                          }),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                          child: TextField(
                              controller: hrefCtrl,
                              decoration: const InputDecoration(
                                  labelText: 'Internal Route (/apna-school/)'))),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                          child: TextField(
                              controller: extUrlCtrl,
                              decoration: const InputDecoration(
                                  labelText:
                                      'External Website URL (optional, e.g. https://offcampuscareer.com)'))),
                      const SizedBox(width: 10),
                      Expanded(
                          child: TextField(
                              controller: extLblCtrl,
                              decoration: const InputDecoration(
                                  labelText: 'External CTA Label'))),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(
                      controller: shortCtrl,
                      maxLines: 2,
                      decoration: const InputDecoration(
                          labelText: 'Short Card Summary')),
                  const SizedBox(height: 10),
                  TextField(
                      controller: fullCtrl,
                      maxLines: 3,
                      decoration: const InputDecoration(
                          labelText: 'Detailed Showcase Description')),
                  const SizedBox(height: 6),
                  AppGradientSwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Purchasable via Software Store'),
                    subtitle: const Text(
                        'Show under the top-bar "Store" tab with licensing checkout'),
                    value: isPurchasable,
                    onChanged: (v) => setD(() => isPurchasable = v),
                  ),
                  AppGradientSwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Active on Website'),
                    value: active,
                    onChanged: (v) => setD(() => active = v),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Save Product')),
          ],
        ),
      ),
    );
    if (saved != true ||
        keyCtrl.text.trim().isEmpty ||
        nameCtrl.text.trim().isEmpty) return;
    try {
      await ApiService().post('/platform/website/products', {
        'product_key': keyCtrl.text.trim(),
        'name': nameCtrl.text.trim(),
        'category': catCtrl.text.trim(),
        'status': status,
        'tier': tier,
        'catalog_group': catalogGroup,
        'is_purchasable': isPurchasable,
        'href': hrefCtrl.text.trim(),
        'external_url': extUrlCtrl.text.trim(),
        'external_label': extLblCtrl.text.trim(),
        'short_desc': shortCtrl.text.trim(),
        'full_desc': fullCtrl.text.trim(),
        'is_active': active,
      });
      await _afterMutation('Product saved.');
    } catch (e) {
      if (mounted) showPlatformToast(context, e.toString(), isError: true);
    }
  }

  // -------------------------------------------------------------------------
  // DIALOG 3: STORE SKU EDITOR (website_shop_items)
  // -------------------------------------------------------------------------
  Future<void> _editShopItemDialog([Map<String, dynamic>? existing]) async {
    final skuCtrl = TextEditingController(text: '${existing?['sku'] ?? ''}');
    final slugCtrl = TextEditingController(text: '${existing?['slug'] ?? ''}');
    final prodKeyCtrl = TextEditingController(
        text: '${existing?['product_key'] ?? 'apna-school'}');
    final titleCtrl =
        TextEditingController(text: '${existing?['title'] ?? ''}');
    final editionCtrl = TextEditingController(
        text: '${existing?['edition'] ?? 'India Edition'}');
    final regCtrl = TextEditingController(
        text: '${existing?['regular_price_inr'] ?? '3999'}');
    final saleCtrl = TextEditingController(
        text: '${existing?['sale_price_inr'] ?? '1999'}');
    final badgeCtrl = TextEditingController(
        text: '${existing?['badge_text'] ?? 'Official License'}');
    final shortCtrl =
        TextEditingController(text: '${existing?['short_desc'] ?? ''}');
    final fullCtrl =
        TextEditingController(text: '${existing?['full_desc'] ?? ''}');
    final featCtrl = TextEditingController(
        text: (existing?['features'] as List? ?? []).join('\n'));
    final termsCtrl = TextEditingController(
        text: (existing?['license_terms'] as List? ?? []).join('\n'));
    final stepsCtrl = TextEditingController(
        text: (existing?['activation_steps'] as List? ?? []).join('\n'));
    bool isActive = existing?['is_active'] != false;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(existing == null
              ? 'Add Software Store SKU'
              : 'Edit SKU: ${existing['sku']}'),
          content: SizedBox(
            width: 620,
            child: SingleChildScrollView(
              padding: const EdgeInsets.only(top: 10),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Expanded(
                          child: TextField(
                              controller: skuCtrl,
                              enabled: existing == null,
                              decoration: const InputDecoration(
                                  labelText: 'SKU Code (e.g. APS-LIFE-IND)'))),
                      const SizedBox(width: 10),
                      Expanded(
                          child: TextField(
                              controller: slugCtrl,
                              decoration: const InputDecoration(
                                  labelText: 'URL Slug'))),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                          child: TextField(
                              controller: prodKeyCtrl,
                              decoration: const InputDecoration(
                                  labelText: 'Linked Product Key'))),
                      const SizedBox(width: 10),
                      Expanded(
                          child: TextField(
                              controller: editionCtrl,
                              decoration: const InputDecoration(
                                  labelText: 'Edition'))),
                    ],
                  ),
                  const SizedBox(height: 8),
                  TextField(
                      controller: titleCtrl,
                      decoration:
                          const InputDecoration(labelText: 'Store Listing Title')),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                          child: TextField(
                              controller: regCtrl,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(
                                  labelText: 'Regular Price (INR)'))),
                      const SizedBox(width: 10),
                      Expanded(
                          child: TextField(
                              controller: saleCtrl,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(
                                  labelText: 'Sale Price (INR)'))),
                      const SizedBox(width: 10),
                      Expanded(
                          child: TextField(
                              controller: badgeCtrl,
                              decoration: const InputDecoration(
                                  labelText: 'Badge Text'))),
                    ],
                  ),
                  const SizedBox(height: 8),
                  TextField(
                      controller: shortCtrl,
                      maxLines: 2,
                      decoration:
                          const InputDecoration(labelText: 'Short Summary')),
                  const SizedBox(height: 8),
                  TextField(
                      controller: fullCtrl,
                      maxLines: 3,
                      decoration:
                          const InputDecoration(labelText: 'Full Description')),
                  const SizedBox(height: 8),
                  TextField(
                      controller: featCtrl,
                      maxLines: 3,
                      decoration: const InputDecoration(
                          labelText: 'Included Features (one per line)')),
                  const SizedBox(height: 8),
                  TextField(
                      controller: termsCtrl,
                      maxLines: 2,
                      decoration: const InputDecoration(
                          labelText: 'License Terms (one per line)')),
                  const SizedBox(height: 8),
                  TextField(
                      controller: stepsCtrl,
                      maxLines: 2,
                      decoration: const InputDecoration(
                          labelText: 'Activation Steps (one per line)')),
                  AppGradientSwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Active in Software Store'),
                    value: isActive,
                    onChanged: (v) => setD(() => isActive = v),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Save SKU')),
          ],
        ),
      ),
    );
    if (ok != true || skuCtrl.text.trim().isEmpty || titleCtrl.text.trim().isEmpty) {
      return;
    }
    List<String> lines(String t) => t
        .split('\n')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    try {
      await ApiService().post('/platform/website/shop', {
        'sku': skuCtrl.text.trim(),
        'slug': slugCtrl.text.trim().isEmpty
            ? skuCtrl.text.trim().toLowerCase()
            : slugCtrl.text.trim(),
        'product_key': prodKeyCtrl.text.trim(),
        'title': titleCtrl.text.trim(),
        'edition': editionCtrl.text.trim(),
        'category': 'License or Activation Key',
        'regular_price_inr': double.tryParse(regCtrl.text.trim()) ?? 0,
        'sale_price_inr': double.tryParse(saleCtrl.text.trim()) ?? 0,
        'badge_text': badgeCtrl.text.trim(),
        'short_desc': shortCtrl.text.trim(),
        'full_desc': fullCtrl.text.trim().isEmpty
            ? shortCtrl.text.trim()
            : fullCtrl.text.trim(),
        'features': lines(featCtrl.text),
        'license_terms': lines(termsCtrl.text),
        'activation_steps': lines(stepsCtrl.text),
        'is_active': isActive,
      });
      await _afterMutation('Store SKU saved to Supabase.');
    } catch (e) {
      if (mounted) showPlatformToast(context, e.toString(), isError: true);
    }
  }

  // -------------------------------------------------------------------------
  // DIALOGS 4-7: SERVICE / INDUSTRY / PORTFOLIO / BLOG / LEGAL / FAQ / TESTIMONIAL
  // -------------------------------------------------------------------------
  Future<void> _editServiceDialog([Map<String, dynamic>? existing]) async {
    final keyCtrl =
        TextEditingController(text: '${existing?['service_key'] ?? ''}');
    final catSlugCtrl = TextEditingController(
        text: '${existing?['category_slug'] ?? 'core-software'}');
    final catTitleCtrl = TextEditingController(
        text: '${existing?['category_title'] ?? 'Software Engineering'}');
    final nameCtrl = TextEditingController(text: '${existing?['name'] ?? ''}');
    final descCtrl =
        TextEditingController(text: '${existing?['short_desc'] ?? ''}');
    final hrefCtrl =
        TextEditingController(text: '${existing?['target_href'] ?? '/solutions/'}');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(existing == null
            ? 'Add Website Service'
            : 'Edit Service: ${existing['name']}'),
        content: SizedBox(
          width: 480,
          child: SingleChildScrollView(
            padding: const EdgeInsets.only(top: 10),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                    controller: keyCtrl,
                    enabled: existing == null,
                    decoration:
                        const InputDecoration(labelText: 'Service Key (slug)')),
                const SizedBox(height: 8),
                TextField(
                    controller: nameCtrl,
                    decoration:
                        const InputDecoration(labelText: 'Service Name')),
                const SizedBox(height: 8),
                TextField(
                    controller: catTitleCtrl,
                    decoration:
                        const InputDecoration(labelText: 'Category Title')),
                const SizedBox(height: 8),
                TextField(
                    controller: catSlugCtrl,
                    decoration:
                        const InputDecoration(labelText: 'Category Slug')),
                const SizedBox(height: 8),
                TextField(
                    controller: descCtrl,
                    maxLines: 2,
                    decoration:
                        const InputDecoration(labelText: 'Short Description')),
                const SizedBox(height: 8),
                TextField(
                    controller: hrefCtrl,
                    decoration: const InputDecoration(labelText: 'Target URL')),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Save')),
        ],
      ),
    );
    if (ok != true || keyCtrl.text.trim().isEmpty || nameCtrl.text.trim().isEmpty) {
      return;
    }
    try {
      await ApiService().post('/platform/website/services', {
        'service_key': keyCtrl.text.trim(),
        'category_slug': catSlugCtrl.text.trim(),
        'category_title': catTitleCtrl.text.trim(),
        'name': nameCtrl.text.trim(),
        'short_desc': descCtrl.text.trim(),
        'target_href': hrefCtrl.text.trim(),
        'is_active': true,
      });
      await _afterMutation('Service saved to Supabase.');
    } catch (e) {
      if (mounted) showPlatformToast(context, e.toString(), isError: true);
    }
  }

  Future<void> _editIndustryDialog([Map<String, dynamic>? existing]) async {
    final keyCtrl =
        TextEditingController(text: '${existing?['industry_key'] ?? ''}');
    final titleCtrl =
        TextEditingController(text: '${existing?['title'] ?? ''}');
    final descCtrl =
        TextEditingController(text: '${existing?['short_desc'] ?? ''}');
    final solCtrl =
        TextEditingController(text: '${existing?['solutions_text'] ?? ''}');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(existing == null
            ? 'Add Industry Sector'
            : 'Edit Industry: ${existing['title']}'),
        content: SizedBox(
          width: 480,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                  controller: keyCtrl,
                  enabled: existing == null,
                  decoration:
                      const InputDecoration(labelText: 'Industry Key (slug)')),
              const SizedBox(height: 8),
              TextField(
                  controller: titleCtrl,
                  decoration: const InputDecoration(labelText: 'Title')),
              const SizedBox(height: 8),
              TextField(
                  controller: descCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(labelText: 'Summary')),
              const SizedBox(height: 8),
              TextField(
                  controller: solCtrl,
                  maxLines: 2,
                  decoration:
                      const InputDecoration(labelText: 'Solutions Approach')),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Save')),
        ],
      ),
    );
    if (ok != true ||
        keyCtrl.text.trim().isEmpty ||
        titleCtrl.text.trim().isEmpty) return;
    try {
      await ApiService().post('/platform/website/industries', {
        'industry_key': keyCtrl.text.trim(),
        'title': titleCtrl.text.trim(),
        'short_desc': descCtrl.text.trim(),
        'solutions_text': solCtrl.text.trim(),
        'is_active': true,
      });
      await _afterMutation('Industry updated in Supabase.');
    } catch (e) {
      if (mounted) showPlatformToast(context, e.toString(), isError: true);
    }
  }

  Future<void> _editPortfolioDialog([Map<String, dynamic>? existing]) async {
    final keyCtrl =
        TextEditingController(text: '${existing?['project_key'] ?? ''}');
    final titleCtrl =
        TextEditingController(text: '${existing?['title'] ?? ''}');
    final catCtrl =
        TextEditingController(text: '${existing?['category'] ?? 'Products'}');
    final statusCtrl =
        TextEditingController(text: '${existing?['status'] ?? 'Live'}');
    final descCtrl =
        TextEditingController(text: '${existing?['short_desc'] ?? ''}');
    final urlCtrl = TextEditingController(
        text: '${existing?['case_study_url'] ?? '/products/'}');
    final stackCtrl = TextEditingController(
        text: (existing?['tech_stack'] as List? ?? []).join(', '));
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(existing == null
            ? 'Add Portfolio Project'
            : 'Edit Portfolio: ${existing['title']}'),
        content: SizedBox(
          width: 480,
          child: SingleChildScrollView(
            padding: const EdgeInsets.only(top: 10),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                    controller: keyCtrl,
                    enabled: existing == null,
                    decoration: const InputDecoration(
                        labelText: 'Project Key (slug)')),
                const SizedBox(height: 8),
                TextField(
                    controller: titleCtrl,
                    decoration:
                        const InputDecoration(labelText: 'Project Title')),
                const SizedBox(height: 8),
                TextField(
                    controller: catCtrl,
                    decoration: const InputDecoration(labelText: 'Category')),
                const SizedBox(height: 8),
                TextField(
                    controller: statusCtrl,
                    decoration: const InputDecoration(
                        labelText: 'Status (Live, In Development, R&D)')),
                const SizedBox(height: 8),
                TextField(
                    controller: descCtrl,
                    maxLines: 2,
                    decoration:
                        const InputDecoration(labelText: 'Short Description')),
                const SizedBox(height: 8),
                TextField(
                    controller: stackCtrl,
                    decoration: const InputDecoration(
                        labelText: 'Platform Capabilities (comma separated)')),
                const SizedBox(height: 8),
                TextField(
                    controller: urlCtrl,
                    decoration: const InputDecoration(
                        labelText: 'Case Study / Product URL')),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Save')),
        ],
      ),
    );
    if (ok != true ||
        keyCtrl.text.trim().isEmpty ||
        titleCtrl.text.trim().isEmpty) return;
    try {
      await ApiService().post('/platform/website/portfolio', {
        'project_key': keyCtrl.text.trim(),
        'title': titleCtrl.text.trim(),
        'category': catCtrl.text.trim(),
        'status': statusCtrl.text.trim(),
        'short_desc': descCtrl.text.trim(),
        'tech_stack': stackCtrl.text
            .split(',')
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toList(),
        'case_study_url': urlCtrl.text.trim(),
        'is_active': true,
      });
      await _afterMutation('Portfolio project saved.');
    } catch (e) {
      if (mounted) showPlatformToast(context, e.toString(), isError: true);
    }
  }

  Future<void> _editLegalDocDialog(Map<String, dynamic> doc) async {
    final badgeCtrl = TextEditingController(text: '${doc['badge'] ?? ''}');
    final titleCtrl = TextEditingController(text: '${doc['title'] ?? ''}');
    final subCtrl = TextEditingController(text: '${doc['subtitle'] ?? ''}');
    final dateCtrl =
        TextEditingController(text: '${doc['effective_date'] ?? '2026'}');
    final mdCtrl = TextEditingController(text: '${doc['content_md'] ?? ''}');
    bool published = doc['is_published'] != false;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text('Edit Legal Document: ${doc['doc_key']}'),
          content: SizedBox(
            width: 640,
            child: SingleChildScrollView(
              padding: const EdgeInsets.only(top: 10),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Expanded(
                          child: TextField(
                              controller: badgeCtrl,
                              decoration: const InputDecoration(
                                  labelText: 'Compliance Badge'))),
                      const SizedBox(width: 10),
                      Expanded(
                          child: TextField(
                              controller: dateCtrl,
                              decoration: const InputDecoration(
                                  labelText: 'Effective Date'))),
                    ],
                  ),
                  const SizedBox(height: 8),
                  TextField(
                      controller: titleCtrl,
                      decoration: const InputDecoration(labelText: 'Title')),
                  const SizedBox(height: 8),
                  TextField(
                      controller: subCtrl,
                      maxLines: 2,
                      decoration: const InputDecoration(labelText: 'Subtitle')),
                  const SizedBox(height: 8),
                  TextField(
                      controller: mdCtrl,
                      maxLines: 10,
                      decoration: const InputDecoration(
                          labelText: 'Document Body (Markdown / Text)')),
                  AppGradientSwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Published'),
                    value: published,
                    onChanged: (v) => setD(() => published = v),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Save Policy')),
          ],
        ),
      ),
    );
    if (ok != true || mdCtrl.text.trim().length < 20) return;
    try {
      await ApiService().put('/platform/website/legal/${doc['doc_key']}', {
        'badge': badgeCtrl.text.trim(),
        'title': titleCtrl.text.trim(),
        'subtitle': subCtrl.text.trim(),
        'effective_date': dateCtrl.text.trim(),
        'content_md': mdCtrl.text.trim(),
        'is_published': published,
      });
      await _afterMutation('Legal document updated.');
    } catch (e) {
      if (mounted) showPlatformToast(context, e.toString(), isError: true);
    }
  }

  Future<void> _editFaqDialog([Map<String, dynamic>? existing]) async {
    final keyCtrl = TextEditingController(text: '${existing?['faq_key'] ?? ''}');
    final catCtrl =
        TextEditingController(text: '${existing?['category'] ?? 'general'}');
    final qCtrl = TextEditingController(text: '${existing?['question'] ?? ''}');
    final aCtrl = TextEditingController(text: '${existing?['answer'] ?? ''}');
    bool active = existing?['is_active'] != false;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(existing == null ? 'Add FAQ Item' : 'Edit FAQ'),
          content: SizedBox(
            width: 520,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                    controller: keyCtrl,
                    enabled: existing == null,
                    decoration: const InputDecoration(labelText: 'FAQ Key')),
                const SizedBox(height: 8),
                TextField(
                    controller: catCtrl,
                    decoration: const InputDecoration(labelText: 'Category')),
                const SizedBox(height: 8),
                TextField(
                    controller: qCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(labelText: 'Question')),
                const SizedBox(height: 8),
                TextField(
                    controller: aCtrl,
                    maxLines: 4,
                    decoration: const InputDecoration(labelText: 'Answer')),
                AppGradientSwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Active'),
                  value: active,
                  onChanged: (v) => setD(() => active = v),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Save FAQ')),
          ],
        ),
      ),
    );
    if (ok != true || keyCtrl.text.trim().isEmpty || qCtrl.text.trim().isEmpty) {
      return;
    }
    try {
      await ApiService().post('/platform/website/faqs', {
        'faq_key': keyCtrl.text.trim(),
        'category': catCtrl.text.trim(),
        'question': qCtrl.text.trim(),
        'answer': aCtrl.text.trim(),
        'is_active': active,
      });
      await _afterMutation('FAQ saved.');
    } catch (e) {
      if (mounted) showPlatformToast(context, e.toString(), isError: true);
    }
  }

  Future<void> _editTestimonialDialog([Map<String, dynamic>? existing]) async {
    final keyCtrl = TextEditingController(
        text: '${existing?['testimonial_key'] ?? ''}');
    final nameCtrl =
        TextEditingController(text: '${existing?['author_name'] ?? ''}');
    final roleCtrl =
        TextEditingController(text: '${existing?['author_role'] ?? ''}');
    final catCtrl = TextEditingController(
        text: '${existing?['category'] ?? 'Verified Client'}');
    final quoteCtrl =
        TextEditingController(text: '${existing?['quote'] ?? ''}');
    bool active = existing?['is_active'] != false;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(existing == null
              ? 'Add Client Testimonial'
              : 'Edit Testimonial'),
          content: SizedBox(
            width: 520,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                    controller: keyCtrl,
                    enabled: existing == null,
                    decoration:
                        const InputDecoration(labelText: 'Testimonial Key')),
                const SizedBox(height: 8),
                TextField(
                    controller: nameCtrl,
                    decoration:
                        const InputDecoration(labelText: 'Author Name')),
                const SizedBox(height: 8),
                TextField(
                    controller: roleCtrl,
                    decoration: const InputDecoration(
                        labelText: 'Organization / Role')),
                const SizedBox(height: 8),
                TextField(
                    controller: catCtrl,
                    decoration: const InputDecoration(labelText: 'Category')),
                const SizedBox(height: 8),
                TextField(
                    controller: quoteCtrl,
                    maxLines: 3,
                    decoration: const InputDecoration(labelText: 'Quote')),
                AppGradientSwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Active'),
                  value: active,
                  onChanged: (v) => setD(() => active = v),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Save')),
          ],
        ),
      ),
    );
    if (ok != true ||
        keyCtrl.text.trim().isEmpty ||
        nameCtrl.text.trim().isEmpty) return;
    try {
      await ApiService().post('/platform/website/testimonials', {
        'testimonial_key': keyCtrl.text.trim(),
        'author_name': nameCtrl.text.trim(),
        'author_role': roleCtrl.text.trim(),
        'category': catCtrl.text.trim(),
        'quote': quoteCtrl.text.trim(),
        'is_active': active,
      });
      await _afterMutation('Testimonial saved.');
    } catch (e) {
      if (mounted) showPlatformToast(context, e.toString(), isError: true);
    }
  }

  Future<void> _updateStatus(String endpoint, String status,
      {String? link}) async {
    try {
      await ApiService().put(endpoint, {
        'status': status,
        if (link != null) 'meeting_link': link,
      });
      await _afterMutation('Status updated to $status.');
    } catch (e) {
      if (mounted) showPlatformToast(context, e.toString(), isError: true);
    }
  }

  Future<void> _openOrderManageDialog(
    Map<String, dynamic> o, {
    String? presetStatus,
  }) async {
    String status = presetStatus ??
        (['pending_verification', 'paid', 'payment_confirmed', 'license_issued', 'refund_requested', 'refunded', 'cancelled'].contains(o['status'])
            ? '${o['status']}'
            : 'pending_verification');
    final keyCtrl = TextEditingController(text: '${o['license_key'] ?? ''}');
    final notesCtrl = TextEditingController(text: '${o['admin_notes'] ?? ''}');
    final refundAmtCtrl = TextEditingController(
      text: '${o['refund_amount'] ?? o['subtotal_inr'] ?? ''}',
    );
    final refundReasonCtrl = TextEditingController(text: '${o['refund_reason'] ?? ''}');
    bool saving = false;

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: Text('Manage Order ${o['order_ref'] ?? ''}'),
          content: SizedBox(
            width: 460,
            child: SingleChildScrollView(
              padding: const EdgeInsets.only(top: 8),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${o['customer_name'] ?? ''} (${o['customer_email'] ?? ''}) • ₹${o['subtotal_inr'] ?? 0}', style: const TextStyle(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 12),
                  AppSearchableDropdownFormField<String>.fromMenuItems(
                    value: status,
                    decoration: const InputDecoration(labelText: 'Order Status', border: OutlineInputBorder()),
                    items: SystemLookupService.instance
                        .cachedCodes(
                          'ORDER_STATUS',
                          platformMode: true,
                        )
                        .map((s) => DropdownMenuItem(value: s, child: Text(s)))
                        .toList(),
                    onChanged: (v) { if (v != null) setS(() => status = v); },
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: keyCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Activation License Key (auto-generated if empty on license_issued)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  if (status == 'refunded' || status == 'refund_requested') ...[
                    const SizedBox(height: 10),
                    TextField(
                      controller: refundAmtCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Refund Amount (INR)',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: refundReasonCtrl,
                      maxLines: 2,
                      decoration: const InputDecoration(
                        labelText: 'Refund Reason *',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  TextField(
                    controller: notesCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'Admin Verification Notes',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: saving ? null : () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(
              onPressed: saving
                  ? null
                  : () async {
                      if (status == 'refunded' && refundReasonCtrl.text.trim().isEmpty && notesCtrl.text.trim().isEmpty) {
                        showPlatformToast(ctx, 'Refund reason is mandatory.', isError: true);
                        return;
                      }
                      setS(() => saving = true);
                      try {
                        await ApiService().put('/platform/website/shop-orders/${o['id']}', {
                          'status': status,
                          if (keyCtrl.text.trim().isNotEmpty) 'license_key': keyCtrl.text.trim(),
                          if (notesCtrl.text.trim().isNotEmpty) 'admin_notes': notesCtrl.text.trim(),
                          if (refundAmtCtrl.text.trim().isNotEmpty && double.tryParse(refundAmtCtrl.text.trim()) != null)
                            'refund_amount': double.parse(refundAmtCtrl.text.trim()),
                          if (refundReasonCtrl.text.trim().isNotEmpty) 'refund_reason': refundReasonCtrl.text.trim(),
                        });
                        if (ctx.mounted) Navigator.pop(ctx, true);
                      } catch (e) {
                        setS(() => saving = false);
                        if (ctx.mounted) showPlatformToast(ctx, e.toString(), isError: true);
                      }
                    },
              child: Text(saving ? 'Saving...' : 'Save Order'),
            ),
          ],
        ),
      ),
    );
    if (saved == true) {
      await _afterMutation('Order updated & customer notified.');
    }
  }

  Future<void> _addRedirectDialog() async {
    final srcCtrl = TextEditingController();
    final dstCtrl = TextEditingController();
    final noteCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Add / Update 301 SEO Redirect'),
        content: SizedBox(
          width: 460,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                  controller: srcCtrl,
                  decoration: const InputDecoration(
                      labelText: 'Source Path (e.g. /old-slug/)')),
              const SizedBox(height: 10),
              TextField(
                  controller: dstCtrl,
                  decoration: const InputDecoration(
                      labelText: 'Target Path (e.g. /new-slug/)')),
              const SizedBox(height: 10),
              TextField(
                  controller: noteCtrl,
                  decoration:
                      const InputDecoration(labelText: 'SEO Rationale')),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Save Redirect')),
        ],
      ),
    );
    if (ok != true ||
        srcCtrl.text.trim().isEmpty ||
        dstCtrl.text.trim().isEmpty) return;
    try {
      await ApiService().post('/platform/website/redirects', {
        'source_path': srcCtrl.text.trim(),
        'target_path': dstCtrl.text.trim(),
        'http_status': 301,
        'rationale': noteCtrl.text.trim(),
        'is_active': true,
      });
      await _afterMutation('Redirect saved.');
    } catch (e) {
      if (mounted) showPlatformToast(context, e.toString(), isError: true);
    }
  }

  Future<void> _deleteEndpoint(String endpoint, String label) async {
    if (!await _confirmDelete(label)) return;
    try {
      await ApiService().delete(endpoint);
      await _afterMutation('Deleted $label.');
    } catch (e) {
      if (mounted) showPlatformToast(context, e.toString(), isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    final activeJobs = _careersSummary['active_public_jobs'] ?? 0;

    return PlatformTabbedScaffold(
      loading: _loading && _pages.isEmpty,
      error: _pages.isEmpty ? _error : null,
      onRetry: _load,
      headerWidgets: [
        PlatformPageHeader(
          eyebrow: 'Dynamic Website CMS',
          title: 'Website CMS, Store & Footer Studio',
          subtitle:
              'Customize header, footer, every public page section, Store SKUs vs external platforms (offcampuscareer.com), bookings, blogs, legal docs & SEO redirects live from Supabase.',
          icon: Icons.web_rounded,
          isLoading: _loading || _saving,
          onRefresh: _load,
          actions: [
            if (_canUpdateWebsite)
              PlatformPageHeader.secondaryButton(
                context: context,
                onPressed: _purgingCache ? () {} : _purgePublicCache,
                icon: Icons.cleaning_services_rounded,
                label: _purgingCache ? 'Clearing Cache...' : 'Clear Cache',
              ),
            PlatformPageHeader.secondaryButton(
              context: context,
              onPressed: () => context.go('/'),
              icon: Icons.public_rounded,
              label: 'View Live Site',
            ),
            if (ref.read(platformAuthProvider).canReadModule('hr'))
              PlatformPageHeader.secondaryButton(
                context: context,
                onPressed: () => context.go('/platform/hr/recruitment'),
                icon: Icons.work_outline_rounded,
                label: 'Manage Jobs',
              ),
            if (_canCreateWebsite)
              PlatformPageHeader.primaryButton(
                onPressed: _addRedirectDialog,
                icon: Icons.alt_route_rounded,
                label: 'Add Redirect',
              ),
          ],
        ),
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (context, c) {
            final cols = c.maxWidth >= 980 ? 5 : (c.maxWidth >= 560 ? 2 : 1);
            final w = (c.maxWidth - (cols - 1) * 10) / cols;
            return Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                SizedBox(
                    width: w,
                    child: PlatformKpiCard(
                        label: 'Dynamic Pages',
                        value: '${_pages.length}',
                        sublabel: 'All multi-page routes',
                        icon: Icons.web_rounded,
                        color: primary)),
                SizedBox(
                    width: w,
                    child: PlatformKpiCard(
                        label: 'Store / Platforms',
                        value: '${_shopItems.length} / ${_products.length}',
                        sublabel: 'SKUs vs Ecosystem platforms',
                        icon: Icons.storefront_rounded,
                        color: const Color(0xFF853BFF))),
                SizedBox(
                    width: w,
                    child: PlatformKpiCard(
                        label: 'Project Enquiries',
                        value: '${_enquiries.length}',
                        sublabel: 'Start a Project leads',
                        icon: Icons.rocket_launch_rounded,
                        color: const Color(0xFF0EA5E9))),
                SizedBox(
                    width: w,
                    child: PlatformKpiCard(
                        label: 'Meeting Bookings',
                        value: '${_bookings.length}',
                        sublabel: 'Live IST slot reservations',
                        icon: Icons.event_available_rounded,
                        color: const Color(0xFF10B981))),
                SizedBox(
                    width: w,
                    child: PlatformKpiCard(
                        label: 'Live Public Jobs',
                        value: '$activeJobs',
                        sublabel: 'Synced with HR Recruitment',
                        icon: Icons.badge_rounded,
                        color: const Color(0xFFF59E0B))),
              ],
            );
          },
        ),
        const SizedBox(height: 12),
      ],
      tabBar: Builder(builder: (context) {
        final visibleTabs = _visibleWebsiteTabs();
        if (visibleTabs.isNotEmpty && !visibleTabs.contains(_tabCtrl.index)) {
          final fallback = visibleTabs.first;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && _tabCtrl.index != fallback) {
              _tabCtrl.animateTo(fallback);
              setState(() {});
            }
          });
        }
        return PlatformTabBar(
          controller: _tabCtrl,
          visibleIndices: visibleTabs,
          onTap: (idx) => syncAdminTabUrl('/platform/website', idx),
          tabs: [
            const PlatformTabItem('Header & Footer',
                icon: Icons.view_quilt_rounded),
            PlatformTabItem('Pages (${_pages.length})',
                icon: Icons.web_asset_rounded),
            const PlatformTabItem('Products & External',
                icon: Icons.view_in_ar_rounded),
            const PlatformTabItem('Store SKUs & Orders',
                icon: Icons.storefront_outlined),
            const PlatformTabItem('Services & Sectors',
                icon: Icons.design_services_rounded),
            const PlatformTabItem('Blogs, Legal & FAQs',
                icon: Icons.article_outlined),
            const PlatformTabItem('Meeting Bookings',
                icon: Icons.calendar_month_rounded),
            const PlatformTabItem('Project Enquiries',
                icon: Icons.assignment_rounded),
            const PlatformTabItem('Careers Control',
                icon: Icons.work_history_rounded),
            const PlatformTabItem('SEO & Redirects',
                icon: Icons.alt_route_rounded),
          ],
        );
      }),
      body: TabBarView(
        physics: const NeverScrollableScrollPhysics(),
        controller: _tabCtrl,
        children: [
          WebsiteHeaderFooterStudioTab(
            headerSettings: _settingMap('header'),
            footerSettings: _settingMap('footer'),
            globalSettings: _settingMap('global'),
            onSaveSetting: _saveSetting,
            onPreviewPublic: () => context.go('/'),
            canUpdate: _canUpdateWebsite,
          ),
          _buildPagesTab(),
          _buildProductsTab(),
          _buildStoreOrdersTab(),
          _buildServicesTab(),
          _buildBlogsLegalTab(),
          _buildBookingsTab(),
          _buildEnquiriesTab(),
          _buildCareersTab(),
          _buildSeoTab(),
        ],
      ),
    );
  }

  Future<void> _showCmsDetailDialog({
    required String title,
    String? subtitle,
    required List<MapEntry<String, String>> fields,
    String? editLabel,
    VoidCallback? onEdit,
  }) async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: GoogleFonts.outfit(fontWeight: FontWeight.w700)),
            if (subtitle != null && subtitle.isNotEmpty)
              Text(subtitle,
                  style: const TextStyle(
                      fontSize: 12,
                      color: Colors.grey,
                      fontWeight: FontWeight.w500)),
          ],
        ),
        content: SizedBox(
          width: 540,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final kv in fields)
                  if (kv.value.trim().isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            kv.key.toUpperCase(),
                            style: GoogleFonts.dmSans(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                              color: Colors.grey,
                              letterSpacing: 0.6,
                            ),
                          ),
                          const SizedBox(height: 3),
                          SelectableText(
                            kv.value,
                            style: const TextStyle(fontSize: 13.5),
                          ),
                        ],
                      ),
                    ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Close')),
          if (onEdit != null)
            FilledButton.icon(
              onPressed: () {
                Navigator.pop(ctx);
                onEdit();
              },
              icon: const Icon(Icons.edit_outlined, size: 16),
              label: Text(editLabel ?? 'Edit'),
            ),
        ],
      ),
    );
  }

  String _cleanSlug(dynamic rawSlug) {
    final slug = '${rawSlug ?? '/'}';
    return slug.length > 1 && slug.endsWith('/')
        ? slug.substring(0, slug.length - 1)
        : slug;
  }

  Widget _viewModeChips(String current, ValueChanged<String> onSelect) {
    return Wrap(
      spacing: 6,
      children: [
        ChoiceChip(
          avatar: const Icon(Icons.table_rows_outlined, size: 15),
          label: const Text('Grid'),
          selected: current == 'grid',
          onSelected: (_) => onSelect('grid'),
        ),
        ChoiceChip(
          avatar: const Icon(Icons.grid_view_rounded, size: 15),
          label: const Text('Cards'),
          selected: current == 'cards',
          onSelected: (_) => onSelect('cards'),
        ),
      ],
    );
  }

  Widget _buildPagesTab() {
    final primary = Theme.of(context).colorScheme.primary;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    bool bannerShown(Map<String, dynamic> p) => (p['sections_json'] is Map &&
            p['sections_json']['cta_banner'] is Map)
        ? p['sections_json']['cta_banner']['show'] != false
        : true;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Wrap(
            spacing: 10,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                'Dynamic Public Pages & SEO Meta Configuration (${_pages.length})',
                style: GoogleFonts.outfit(
                    fontSize: 15, fontWeight: FontWeight.w700),
              ),
              _viewModeChips(
                  _pagesViewMode, (v) => setState(() => _pagesViewMode = v)),
            ],
          ),
        ),
        Expanded(
          child: _pagesViewMode == 'cards'
              ? SingleChildScrollView(
                  child: LayoutBuilder(
                    builder: (ctx, c) {
                      final cols =
                          c.maxWidth >= 1040 ? 3 : (c.maxWidth >= 660 ? 2 : 1);
                      final w = cols == 1
                          ? c.maxWidth
                          : (c.maxWidth - (cols - 1) * 14) / cols;
                      return Wrap(
                        spacing: 14,
                        runSpacing: 14,
                        children: [
                          for (var i = 0; i < _pages.length; i++)
                            _buildPageCard(_pages[i], i, w, isDark, primary,
                                bannerShown(_pages[i])),
                        ],
                      );
                    },
                  ),
                )
              : CommonGrid<Map<String, dynamic>>(
                  title: 'Website Pages & Hero/SEO Settings',
                  storageKey: 'cms_pages_grid',
                  items: _pages,
                  itemKey: (p) => '${p['page_key'] ?? p['slug'] ?? ''}',
                  loading: _loading,
                  onRefresh: _load,
                  defaultPageSize: 15,
                  rowHeight: 58,
                  searchHint: 'Search page name, route slug, hero or SEO title...',
                  searchMatcher: (p) =>
                      '${p['nav_label'] ?? ''} ${p['slug'] ?? ''} ${p['hero_title'] ?? ''} ${p['seo_title'] ?? ''}',
                  filters: [
                    CommonGridFilter<Map<String, dynamic>>(
                      label: 'CTA Banner',
                      options: const ['Enabled', 'Hidden'],
                      filterFn: (p, opt) =>
                          opt == 'Enabled' ? bannerShown(p) : !bannerShown(p),
                    ),
                  ],
                  onRowTap: _canUpdateWebsite ? (p) => _editPageDialog(p) : null,
                  columns: [
                    CommonGridColumn(
                      label: 'Page & Slug Route',
                      width: 225,
                      compare: (a, b) => '${a['nav_label'] ?? ''}'
                          .compareTo('${b['nav_label'] ?? ''}'),
                      cellBuilder: (p) => Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text('${p['nav_label'] ?? '-'}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  fontWeight: FontWeight.w700, fontSize: 13)),
                          Text('${p['slug'] ?? '/'}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.jetBrainsMono(
                                  fontSize: 11, color: primary)),
                        ],
                      ),
                    ),
                    CommonGridColumn(
                      label: 'Hero Headline',
                      width: 280,
                      cellBuilder: (p) => Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            '${p['hero_title'] ?? ''} ${p['hero_highlight'] ?? ''}'
                                .trim(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontWeight: FontWeight.w600, fontSize: 12.5),
                          ),
                          Text('${p['hero_badge'] ?? p['page_key'] ?? ''}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  fontSize: 11, color: Colors.grey)),
                        ],
                      ),
                    ),
                    CommonGridColumn(
                      label: 'SEO Title',
                      width: 255,
                      cellBuilder: (p) {
                        final st = '${p['seo_title'] ?? ''}';
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(st,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 12)),
                            Text('${st.length} chars',
                                style: const TextStyle(
                                    fontSize: 10.5, color: Colors.grey)),
                          ],
                        );
                      },
                    ),
                    CommonGridColumn(
                      label: 'CTA Banner',
                      width: 115,
                      cellBuilder: (p) => Align(
                        alignment: Alignment.centerLeft,
                        child: PlatformStatusBadge(
                            bannerShown(p) ? 'active' : 'suspended'),
                      ),
                    ),
                    CommonGridColumn(
                      label: 'Actions',
                      width: 210,
                      cellBuilder: (p) => Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            tooltip: 'Open Live Page',
                            onPressed: () =>
                                context.go(_cleanSlug(p['slug'])),
                            icon: const Icon(Icons.open_in_new_rounded, size: 17),
                          ),
                          if ('${p['page_key'] ?? ''}' == 'announcements' &&
                              ref
                                  .read(platformAuthProvider)
                                  .canReadModule('announcements'))
                            IconButton(
                              tooltip: 'CMS & Subscribers',
                              onPressed: () =>
                                  context.go('/platform/announcements?tab=2'),
                              icon:
                                  const Icon(Icons.campaign_outlined, size: 17),
                            ),
                          if (_canUpdateWebsite)
                            FilledButton.tonalIcon(
                              onPressed: () => _editPageDialog(p),
                              icon: const Icon(Icons.edit_outlined, size: 15),
                              label: const Text('Configure'),
                            ),
                        ],
                      ),
                    ),
                  ],
                  mobileCardBuilder: (mCtx, p) => _buildPageCard(
                    p,
                    0,
                    MediaQuery.sizeOf(mCtx).width - 40,
                    isDark,
                    primary,
                    bannerShown(p),
                  ),
                ),
        ),
      ],
    );
  }

  Widget _buildPageCard(Map<String, dynamic> p, int i, double width,
      bool isDark, Color primary, bool bannerShow) {
    return Container(
      width: width,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF0F172A) : Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isDark ? const Color(0xFF1E293B) : const Color(0xFFE2E8F0),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 13,
                backgroundColor: primary.withValues(alpha: 0.14),
                child: Text('${i + 1}',
                    style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                        color: primary)),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text('${p['nav_label'] ?? ''}',
                    style: GoogleFonts.outfit(
                        fontSize: 15.5, fontWeight: FontWeight.w700)),
              ),
              PlatformStatusBadge(bannerShow ? 'active' : 'suspended'),
            ],
          ),
          const SizedBox(height: 6),
          Text('${p['slug'] ?? '/'}',
              style: GoogleFonts.jetBrainsMono(fontSize: 11.5, color: primary)),
          const SizedBox(height: 8),
          Text(
            '${p['hero_title'] ?? ''} ${p['hero_highlight'] ?? ''}',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12.5),
          ),
          const SizedBox(height: 4),
          Text(
            'SEO: ${p['seo_title'] ?? ''}',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 11.5, color: Colors.grey),
          ),
          const Divider(height: 18),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              IconButton(
                tooltip: 'Open Live Page',
                onPressed: () => context.go(_cleanSlug(p['slug'])),
                icon: const Icon(Icons.open_in_new_rounded, size: 18),
              ),
              if (_canUpdateWebsite)
                FilledButton.tonalIcon(
                  onPressed: () => _editPageDialog(p),
                  icon: const Icon(Icons.edit_outlined, size: 15),
                  label: const Text('Configure'),
                ),
            ],
          ),
        ],
      ),
    );
  }

  String _productGroupLabel(Map<String, dynamic> p) {
    final isStore =
        p['is_purchasable'] == true || '${p['catalog_group'] ?? ''}' == 'store';
    final extUrl = '${p['external_url'] ?? ''}'.trim();
    if (isStore) return 'Store Purchasable';
    if (extUrl.isNotEmpty) {
      return 'External: ${extUrl.replaceFirst(RegExp(r'^https?://'), '')} ↗';
    }
    return '${p['catalog_group'] ?? ''}' == 'pipeline'
        ? 'Pipeline / R&D'
        : 'Dedicated Platform';
  }

  Widget _buildProductsTab() {
    final primary = Theme.of(context).colorScheme.primary;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final filtered = _products.where((p) {
      final isStore = p['is_purchasable'] == true ||
          '${p['catalog_group'] ?? ''}' == 'store';
      final isPipe = '${p['catalog_group'] ?? p['tier'] ?? ''}' == 'pipeline';
      if (_productFilter == 'store') return isStore;
      if (_productFilter == 'platform') return !isStore && !isPipe;
      if (_productFilter == 'pipeline') return isPipe;
      return true;
    }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.spaceBetween,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  ChoiceChip(
                    label: Text('All (${_products.length})'),
                    selected: _productFilter == 'all',
                    onSelected: (_) => setState(() => _productFilter = 'all'),
                  ),
                  ChoiceChip(
                    label: const Text('Store Purchasable'),
                    selected: _productFilter == 'store',
                    onSelected: (_) => setState(() => _productFilter = 'store'),
                  ),
                  ChoiceChip(
                    label: const Text('Dedicated / External Platforms'),
                    selected: _productFilter == 'platform',
                    onSelected: (_) =>
                        setState(() => _productFilter = 'platform'),
                  ),
                  ChoiceChip(
                    label: const Text('Pipeline & R&D'),
                    selected: _productFilter == 'pipeline',
                    onSelected: (_) =>
                        setState(() => _productFilter = 'pipeline'),
                  ),
                ],
              ),
              Wrap(
                spacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  _viewModeChips(_productsViewMode,
                      (v) => setState(() => _productsViewMode = v)),
                  if (_canCreateWebsite && _productsViewMode == 'cards')
                    PlatformPageHeader.primaryButton(
                      onPressed: () => _editProductDialog(),
                      icon: Icons.add_rounded,
                      label: 'Add Product / Platform',
                    ),
                ],
              ),
            ],
          ),
        ),
        Expanded(
          child: _productsViewMode == 'cards'
              ? SingleChildScrollView(
                  child: LayoutBuilder(
                    builder: (ctx, c) {
                      final cols =
                          c.maxWidth >= 1040 ? 3 : (c.maxWidth >= 660 ? 2 : 1);
                      final w = cols == 1
                          ? c.maxWidth
                          : (c.maxWidth - (cols - 1) * 14) / cols;
                      return Wrap(
                        spacing: 14,
                        runSpacing: 14,
                        children: [
                          for (final p in filtered)
                            _buildProductCard(p, w, isDark, primary),
                        ],
                      );
                    },
                  ),
                )
              : CommonGrid<Map<String, dynamic>>(
                  title: 'Products, Store Platforms & R&D Pipeline',
                  storageKey: 'cms_products_grid',
                  items: filtered,
                  itemKey: (p) => '${p['product_key'] ?? p['name'] ?? ''}',
                  loading: _loading,
                  onRefresh: _load,
                  rowHeight: 60,
                  searchHint: 'Search product name, category, route, domain...',
                  searchMatcher: (p) =>
                      '${p['name'] ?? ''} ${p['product_key'] ?? ''} ${p['category'] ?? ''} ${p['short_desc'] ?? ''} ${p['href'] ?? ''} ${p['external_url'] ?? ''}',
                  extraCommandActions: [
                    if (_canCreateWebsite)
                      PlatformPageHeader.primaryButton(
                        onPressed: () => _editProductDialog(),
                        icon: Icons.add_rounded,
                        label: 'Add Product / Platform',
                      ),
                  ],
                  onRowTap:
                      _canUpdateWebsite ? (p) => _editProductDialog(p) : null,
                  columns: [
                    CommonGridColumn(
                      label: 'Product / Platform',
                      width: 230,
                      compare: (a, b) =>
                          '${a['name'] ?? ''}'.compareTo('${b['name'] ?? ''}'),
                      cellBuilder: (p) => Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text('${p['name'] ?? ''}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  fontWeight: FontWeight.w700, fontSize: 13)),
                          Text('${p['category'] ?? ''}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  fontSize: 11, color: Colors.grey)),
                        ],
                      ),
                    ),
                    CommonGridColumn(
                      label: 'Distribution',
                      width: 205,
                      cellBuilder: (p) => Align(
                        alignment: Alignment.centerLeft,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 9, vertical: 3),
                          decoration: BoxDecoration(
                            color: primary.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            _productGroupLabel(p),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: primary),
                          ),
                        ),
                      ),
                    ),
                    CommonGridColumn(
                      label: 'Route / Domain',
                      width: 215,
                      cellBuilder: (p) {
                        final ext = '${p['external_url'] ?? ''}'.trim();
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text('${p['href'] ?? '-'}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.jetBrainsMono(
                                    fontSize: 11.5, color: primary)),
                            if (ext.isNotEmpty)
                              Text(ext,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                      fontSize: 10.5, color: Colors.grey)),
                          ],
                        );
                      },
                    ),
                    CommonGridColumn(
                      label: 'Status',
                      width: 115,
                      cellBuilder: (p) => Align(
                        alignment: Alignment.centerLeft,
                        child:
                            PlatformStatusBadge('${p['status'] ?? 'active'}'),
                      ),
                    ),
                    CommonGridColumn(
                      label: 'Actions',
                      width: 130,
                      cellBuilder: (p) => Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (_canUpdateWebsite)
                            IconButton(
                              tooltip: 'Edit Product',
                              icon: const Icon(Icons.edit_outlined, size: 17),
                              onPressed: () => _editProductDialog(p),
                            ),
                          if (_canDeleteWebsite)
                            IconButton(
                              tooltip: 'Delete Product',
                              icon: const Icon(Icons.delete_outline,
                                  size: 17, color: Color(0xFFEF4444)),
                              onPressed: () => _deleteEndpoint(
                                '/platform/website/products/${p['product_key']}',
                                '${p['name']}',
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                  mobileCardBuilder: (mCtx, p) => _buildProductCard(
                    p,
                    MediaQuery.sizeOf(mCtx).width - 40,
                    isDark,
                    primary,
                  ),
                ),
        ),
      ],
    );
  }

  Widget _buildProductCard(
      Map<String, dynamic> p, double width, bool isDark, Color primary) {
    final extUrl = '${p['external_url'] ?? ''}'.trim();
    return Container(
      width: width,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF0F172A) : Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isDark ? const Color(0xFF1E293B) : const Color(0xFFE2E8F0),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text('${p['name'] ?? ''}',
                    style: GoogleFonts.outfit(
                        fontSize: 16, fontWeight: FontWeight.w700)),
              ),
              PlatformStatusBadge('${p['status'] ?? 'active'}'),
            ],
          ),
          const SizedBox(height: 4),
          Text('${p['category'] ?? ''} • ${_productGroupLabel(p)}',
              style: TextStyle(
                  fontSize: 11.5, color: primary, fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          Text('${p['short_desc'] ?? ''}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12.5, color: Colors.grey)),
          const SizedBox(height: 8),
          Text('${p['href'] ?? ''}${extUrl.isNotEmpty ? ' • $extUrl' : ''}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.jetBrainsMono(fontSize: 11, color: Colors.grey)),
          const Divider(height: 18),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              if (_canUpdateWebsite)
                FilledButton.tonalIcon(
                  onPressed: () => _editProductDialog(p),
                  icon: const Icon(Icons.edit_outlined, size: 15),
                  label: const Text('Edit'),
                ),
              if (_canDeleteWebsite)
                IconButton(
                  tooltip: 'Delete',
                  icon: const Icon(Icons.delete_outline,
                      size: 18, color: Color(0xFFEF4444)),
                  onPressed: () => _deleteEndpoint(
                    '/platform/website/products/${p['product_key']}',
                    '${p['name']}',
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildStoreOrdersTab() {
    final primary = Theme.of(context).colorScheme.primary;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final orderStatuses = SystemLookupService.instance
        .cachedCodes('ORDER_STATUS', platformMode: true);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  ChoiceChip(
                    avatar: const Icon(Icons.inventory_2_outlined, size: 15),
                    label: Text('Store SKUs (${_shopItems.length})'),
                    selected: _storeSubView == 0,
                    onSelected: (_) => setState(() => _storeSubView = 0),
                  ),
                  ChoiceChip(
                    avatar: const Icon(Icons.receipt_long_outlined, size: 15),
                    label:
                        Text('Customer License Orders (${_shopOrders.length})'),
                    selected: _storeSubView == 1,
                    onSelected: (_) => setState(() => _storeSubView = 1),
                  ),
                ],
              ),
              if (_storeSubView == 0)
                Wrap(
                  spacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    _viewModeChips(_storeViewMode,
                        (v) => setState(() => _storeViewMode = v)),
                    if (_canCreateWebsite && _storeViewMode == 'cards')
                      PlatformPageHeader.primaryButton(
                        onPressed: () => _editShopItemDialog(),
                        icon: Icons.add_rounded,
                        label: 'Add Store SKU',
                      ),
                  ],
                ),
            ],
          ),
        ),
        Expanded(
          child: _storeSubView == 0
              ? (_storeViewMode == 'cards'
                  ? SingleChildScrollView(
                      child: LayoutBuilder(
                        builder: (ctx, c) {
                          final cols = c.maxWidth >= 1040
                              ? 3
                              : (c.maxWidth >= 660 ? 2 : 1);
                          final w = cols == 1
                              ? c.maxWidth
                              : (c.maxWidth - (cols - 1) * 14) / cols;
                          return Wrap(
                            spacing: 14,
                            runSpacing: 14,
                            children: [
                              for (final s in _shopItems)
                                _buildSkuCard(s, w, isDark, primary),
                            ],
                          );
                        },
                      ),
                    )
                  : CommonGrid<Map<String, dynamic>>(
                      title: 'Commercial Store Software SKUs',
                      storageKey: 'cms_store_skus_grid',
                      items: _shopItems,
                      itemKey: (s) => '${s['sku'] ?? s['title'] ?? ''}',
                      loading: _loading,
                      onRefresh: _load,
                      rowHeight: 58,
                      searchHint: 'Search SKU, title, product key, edition...',
                      searchMatcher: (s) =>
                          '${s['title'] ?? ''} ${s['sku'] ?? ''} ${s['product_key'] ?? ''} ${s['edition'] ?? ''}',
                      extraCommandActions: [
                        if (_canCreateWebsite)
                          PlatformPageHeader.primaryButton(
                            onPressed: () => _editShopItemDialog(),
                            icon: Icons.add_rounded,
                            label: 'Add Store SKU',
                          ),
                      ],
                      onRowTap: _canUpdateWebsite
                          ? (s) => _editShopItemDialog(s)
                          : null,
                      columns: [
                        CommonGridColumn(
                          label: 'SKU & Title',
                          width: 250,
                          compare: (a, b) => '${a['title'] ?? ''}'
                              .compareTo('${b['title'] ?? ''}'),
                          cellBuilder: (s) => Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text('${s['title'] ?? ''}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 13)),
                              Text('${s['sku'] ?? ''}',
                                  style: GoogleFonts.jetBrainsMono(
                                      fontSize: 11, color: primary)),
                            ],
                          ),
                        ),
                        CommonGridColumn(
                          label: 'Product & Edition',
                          width: 210,
                          cellBuilder: (s) => Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text('${s['product_key'] ?? '-'}',
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                      fontSize: 12.5)),
                              Text('${s['edition'] ?? 'Standard'}',
                                  style: const TextStyle(
                                      fontSize: 11, color: Colors.grey)),
                            ],
                          ),
                        ),
                        CommonGridColumn(
                          label: 'Pricing (INR)',
                          width: 195,
                          compare: (a, b) => ((a['sale_price_inr'] as num?) ?? 0)
                              .compareTo((b['sale_price_inr'] as num?) ?? 0),
                          cellBuilder: (s) {
                            final reg = (s['regular_price_inr'] as num?) ?? 0;
                            final sale = (s['sale_price_inr'] as num?) ?? 0;
                            final pct = (reg > 0 && sale < reg)
                                ? (((reg - sale) / reg) * 100).round()
                                : 0;
                            return Row(
                              children: [
                                if (reg > sale)
                                  Padding(
                                    padding: const EdgeInsets.only(right: 6),
                                    child: Text('₹$reg',
                                        style: const TextStyle(
                                            decoration:
                                                TextDecoration.lineThrough,
                                            fontSize: 11.5,
                                            color: Colors.grey)),
                                  ),
                                Text('₹$sale',
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w800,
                                        fontSize: 13)),
                                if (pct > 0) ...[
                                  const SizedBox(width: 6),
                                  Text('$pct% OFF',
                                      style: const TextStyle(
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.w800,
                                          color: Color(0xFF10B981))),
                                ],
                              ],
                            );
                          },
                        ),
                        CommonGridColumn(
                          label: 'Badge',
                          width: 130,
                          cellBuilder: (s) => Align(
                            alignment: Alignment.centerLeft,
                            child: PlatformStatusBadge(
                                '${s['badge_text'] ?? 'active'}'),
                          ),
                        ),
                        CommonGridColumn(
                          label: 'Actions',
                          width: 120,
                          cellBuilder: (s) => Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (_canUpdateWebsite)
                                IconButton(
                                  tooltip: 'Edit SKU',
                                  icon: const Icon(Icons.edit_outlined, size: 17),
                                  onPressed: () => _editShopItemDialog(s),
                                ),
                              if (_canDeleteWebsite)
                                IconButton(
                                  tooltip: 'Delete SKU',
                                  icon: const Icon(Icons.delete_outline,
                                      size: 17, color: Color(0xFFEF4444)),
                                  onPressed: () => _deleteEndpoint(
                                    '/platform/website/shop/${s['sku']}',
                                    '${s['title']} (${s['sku']})',
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                      mobileCardBuilder: (mCtx, s) => _buildSkuCard(
                        s,
                        MediaQuery.sizeOf(mCtx).width - 40,
                        isDark,
                        primary,
                      ),
                    ))
              : CommonGrid<Map<String, dynamic>>(
                  title: 'Customer License Orders',
                  storageKey: 'cms_store_orders_grid',
                  items: _shopOrders,
                  itemKey: (o) => '${o['id'] ?? o['order_ref'] ?? ''}',
                  loading: _loading,
                  onRefresh: _load,
                  rowHeight: 62,
                  searchHint: 'Search order ref, customer, email, org, key...',
                  searchMatcher: (o) =>
                      '${o['order_ref'] ?? ''} ${o['customer_name'] ?? ''} ${o['customer_email'] ?? ''} ${o['organization_name'] ?? ''} ${o['license_key'] ?? ''}',
                  filters: [
                    if (orderStatuses.isNotEmpty)
                      CommonGridFilter<Map<String, dynamic>>(
                        label: 'Status',
                        options: orderStatuses,
                        filterFn: (o, opt) => '${o['status'] ?? ''}' == opt,
                      ),
                  ],
                  onRowTap: (o) => _openOrderManageDialog(o),
                  columns: [
                    CommonGridColumn(
                      label: 'Order Ref',
                      width: 155,
                      cellBuilder: (o) => Text('${o['order_ref'] ?? '-'}',
                          style: GoogleFonts.jetBrainsMono(
                              fontWeight: FontWeight.w700,
                              fontSize: 12,
                              color: primary)),
                    ),
                    CommonGridColumn(
                      label: 'Customer & Org',
                      width: 245,
                      cellBuilder: (o) => Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            '${o['customer_name'] ?? ''}${(o['organization_name'] ?? '').toString().isNotEmpty ? ' • ${o['organization_name']}' : ''}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontWeight: FontWeight.w700, fontSize: 12.5),
                          ),
                          Text(
                            '${o['customer_email'] ?? ''} • ${o['customer_phone'] ?? ''}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 11, color: Colors.grey),
                          ),
                        ],
                      ),
                    ),
                    CommonGridColumn(
                      label: 'Amount',
                      width: 110,
                      compare: (a, b) => ((a['subtotal_inr'] as num?) ?? 0)
                          .compareTo((b['subtotal_inr'] as num?) ?? 0),
                      cellBuilder: (o) => Text('₹${o['subtotal_inr'] ?? 0}',
                          style: const TextStyle(
                              fontWeight: FontWeight.w800, fontSize: 13)),
                    ),
                    CommonGridColumn(
                      label: 'Ordered At',
                      width: 165,
                      compare: (a, b) => '${a['created_at'] ?? ''}'
                          .compareTo('${b['created_at'] ?? ''}'),
                      cellBuilder: (o) => _buildTimestampCell(o['created_at']),
                    ),
                    CommonGridColumn(
                      label: 'License / Refund',
                      width: 195,
                      cellBuilder: (o) {
                        final lk = '${o['license_key'] ?? ''}'.trim();
                        final rf = '${o['refund_status'] ?? ''}'.trim();
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              lk.isNotEmpty ? lk : 'Pending Key Issue',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.jetBrainsMono(
                                  fontSize: 11,
                                  color: lk.isNotEmpty
                                      ? const Color(0xFF10B981)
                                      : Colors.grey),
                            ),
                            if (rf.isNotEmpty)
                              Text(
                                'Refund: $rf (₹${o['refund_amount'] ?? o['subtotal_inr'] ?? 0})',
                                style: const TextStyle(
                                    fontSize: 10.5, color: Color(0xFFF59E0B)),
                              ),
                          ],
                        );
                      },
                    ),
                    CommonGridColumn(
                      label: 'Order Status',
                      width: 190,
                      cellBuilder: (o) {
                        final curStatus = orderStatuses.contains(o['status'])
                            ? '${o['status']}'
                            : (orderStatuses.isNotEmpty
                                ? orderStatuses.first
                                : 'pending_verification');
                        return _canUpdateWebsite
                            ? AppSearchableDropdown<String>.fromMenuItems(
                                value: curStatus,
                                compact: true,
                                hint: 'Order Status',
                                items: orderStatuses
                                    .map((st) => DropdownMenuItem(
                                        value: st, child: Text(st)))
                                    .toList(),
                                onChanged: (v) {
                                  if (v == 'refunded') {
                                    _openOrderManageDialog(o,
                                        presetStatus: 'refunded');
                                  } else if (v != null) {
                                    _updateStatus(
                                        '/platform/website/shop-orders/${o['id']}',
                                        v);
                                  }
                                },
                              )
                            : PlatformStatusBadge(curStatus);
                      },
                    ),
                    CommonGridColumn(
                      label: 'Actions',
                      width: 120,
                      cellBuilder: (o) => _canUpdateWebsite
                          ? FilledButton.tonalIcon(
                              onPressed: () => _openOrderManageDialog(o),
                              icon: const Icon(Icons.vpn_key_outlined, size: 15),
                              label: const Text('Manage'),
                            )
                          : const SizedBox.shrink(),
                    ),
                  ],
                  mobileCardBuilder: (_, o) => Card(
                    margin: const EdgeInsets.only(bottom: 8),
                    child: ListTile(
                      title: Text(
                          '${o['order_ref'] ?? ''} • ${o['customer_name'] ?? ''} (₹${o['subtotal_inr'] ?? 0})',
                          style: const TextStyle(fontWeight: FontWeight.w700)),
                      subtitle: Text(
                        '${o['customer_email'] ?? ''}${(o['created_at'] ?? '').toString().isNotEmpty ? ' • ${DateFormatter.formatDateTime(o['created_at'])}' : ''}',
                      ),
                      trailing: _canUpdateWebsite
                          ? OutlinedButton(
                              onPressed: () => _openOrderManageDialog(o),
                              child: const Text('Manage'),
                            )
                          : PlatformStatusBadge('${o['status'] ?? ''}'),
                    ),
                  ),
                ),
        ),
      ],
    );
  }

  Widget _buildTimestampCell(dynamic rawTimestamp) {
    final raw = (rawTimestamp ?? '').toString().trim();
    if (raw.isEmpty || raw == 'null') {
      return const Text('--', style: TextStyle(fontSize: 12, color: Colors.grey));
    }
    final dateStr = DateFormatter.formatDate(raw, fallback: raw);
    final timeStr = DateFormatter.formatTime(raw, fallback: '');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Text(
          dateStr,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12),
        ),
        if (timeStr.isNotEmpty)
          Text(
            '$timeStr • ${DateFormatter.utcOffsetLabel}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 11, color: Colors.grey),
          ),
      ],
    );
  }

  Widget _buildSkuCard(
      Map<String, dynamic> s, double width, bool isDark, Color primary) {
    final reg = (s['regular_price_inr'] as num?) ?? 0;
    final sale = (s['sale_price_inr'] as num?) ?? 0;
    return Container(
      width: width,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF0F172A) : Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isDark ? const Color(0xFF1E293B) : const Color(0xFFE2E8F0),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text('${s['title'] ?? ''}',
                    style: GoogleFonts.outfit(
                        fontSize: 16, fontWeight: FontWeight.w700)),
              ),
              PlatformStatusBadge('${s['badge_text'] ?? 'active'}'),
            ],
          ),
          const SizedBox(height: 4),
          Text('${s['sku'] ?? ''} • ${s['product_key'] ?? ''} • ${s['edition'] ?? ''}',
              style: GoogleFonts.jetBrainsMono(fontSize: 11, color: primary)),
          const SizedBox(height: 10),
          Row(
            children: [
              if (reg > sale)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Text('₹$reg',
                      style: const TextStyle(
                          decoration: TextDecoration.lineThrough,
                          fontSize: 13,
                          color: Colors.grey)),
                ),
              Text('₹$sale',
                  style: GoogleFonts.outfit(
                      fontSize: 22, fontWeight: FontWeight.w800, color: primary)),
            ],
          ),
          const Divider(height: 18),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              if (_canUpdateWebsite)
                FilledButton.tonalIcon(
                  onPressed: () => _editShopItemDialog(s),
                  icon: const Icon(Icons.edit_outlined, size: 15),
                  label: const Text('Edit SKU'),
                ),
              if (_canDeleteWebsite)
                IconButton(
                  tooltip: 'Delete SKU',
                  icon: const Icon(Icons.delete_outline,
                      size: 18, color: Color(0xFFEF4444)),
                  onPressed: () => _deleteEndpoint(
                    '/platform/website/shop/${s['sku']}',
                    '${s['title']} (${s['sku']})',
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildServicesTab() {
    final primary = Theme.of(context).colorScheme.primary;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  ChoiceChip(
                    avatar: const Icon(Icons.design_services_outlined, size: 15),
                    label: Text('Services (${_services.length})'),
                    selected: _servicesSubView == 0,
                    onSelected: (_) => setState(() => _servicesSubView = 0),
                  ),
                  ChoiceChip(
                    avatar: const Icon(Icons.apartment_rounded, size: 15),
                    label: Text('Industries (${_industries.length})'),
                    selected: _servicesSubView == 1,
                    onSelected: (_) => setState(() => _servicesSubView = 1),
                  ),
                  ChoiceChip(
                    avatar: const Icon(Icons.work_outline_rounded, size: 15),
                    label: Text('Portfolio Projects (${_portfolio.length})'),
                    selected: _servicesSubView == 2,
                    onSelected: (_) => setState(() => _servicesSubView = 2),
                  ),
                ],
              ),
              _viewModeChips(_servicesViewMode,
                  (v) => setState(() => _servicesViewMode = v)),
            ],
          ),
        ),
        Expanded(
          child: switch (_servicesSubView) {
            1 => _buildIndustriesView(isDark, primary),
            2 => _buildPortfolioView(isDark, primary),
            _ => _buildServiceItemsView(isDark, primary),
          },
        ),
      ],
    );
  }

  Widget _buildServiceItemsView(bool isDark, Color primary) {
    if (_servicesViewMode == 'cards') {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_canCreateWebsite)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Align(
                alignment: Alignment.centerRight,
                child: PlatformPageHeader.primaryButton(
                  onPressed: () => _editServiceDialog(),
                  icon: Icons.add_rounded,
                  label: 'Add Service',
                ),
              ),
            ),
          Expanded(
            child: SingleChildScrollView(
              child: LayoutBuilder(
                builder: (ctx, c) {
                  final cols =
                      c.maxWidth >= 1040 ? 3 : (c.maxWidth >= 660 ? 2 : 1);
                  final w = cols == 1
                      ? c.maxWidth
                      : (c.maxWidth - (cols - 1) * 14) / cols;
                  return Wrap(
                    spacing: 14,
                    runSpacing: 14,
                    children: [
                      for (final s in _services)
                        Container(
                          width: w,
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color:
                                isDark ? const Color(0xFF0F172A) : Colors.white,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: isDark
                                  ? const Color(0xFF1E293B)
                                  : const Color(0xFFE2E8F0),
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('${s['name'] ?? ''}',
                                  style: GoogleFonts.outfit(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w700)),
                              Text('${s['category_title'] ?? ''}',
                                  style: TextStyle(
                                      fontSize: 11.5,
                                      color: primary,
                                      fontWeight: FontWeight.w700)),
                              const SizedBox(height: 8),
                              Text('${s['short_desc'] ?? ''}',
                                  maxLines: 3,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                      fontSize: 12.5, color: Colors.grey)),
                              const Divider(height: 18),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.end,
                                children: [
                                  if (_canUpdateWebsite)
                                    FilledButton.tonalIcon(
                                      onPressed: () => _editServiceDialog(s),
                                      icon: const Icon(Icons.edit_outlined,
                                          size: 15),
                                      label: const Text('Edit'),
                                    ),
                                  if (_canDeleteWebsite)
                                    IconButton(
                                      icon: const Icon(Icons.delete_outline,
                                          size: 18, color: Color(0xFFEF4444)),
                                      onPressed: () => _deleteEndpoint(
                                        '/platform/website/services/${s['service_key']}',
                                        '${s['name']}',
                                      ),
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
          ),
        ],
      );
    }

    return CommonGrid<Map<String, dynamic>>(
      title: 'Solutions & Engineering Services (${_services.length})',
      storageKey: 'cms_services_grid',
      items: _services,
      itemKey: (s) => '${s['service_key'] ?? s['name'] ?? ''}',
      loading: _loading,
      onRefresh: _load,
      rowHeight: 58,
      searchHint: 'Search service name, category, summary...',
      searchMatcher: (s) =>
          '${s['name'] ?? ''} ${s['category_title'] ?? ''} ${s['short_desc'] ?? ''}',
      extraCommandActions: [
        if (_canCreateWebsite)
          PlatformPageHeader.primaryButton(
            onPressed: () => _editServiceDialog(),
            icon: Icons.add_rounded,
            label: 'Add Service',
          ),
      ],
      onRowTap: _canUpdateWebsite ? (s) => _editServiceDialog(s) : null,
      columns: [
        CommonGridColumn(
          label: 'Service Name & Key',
          width: 240,
          compare: (a, b) =>
              '${a['name'] ?? ''}'.compareTo('${b['name'] ?? ''}'),
          cellBuilder: (s) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text('${s['name'] ?? ''}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontWeight: FontWeight.w700, fontSize: 13)),
              Text('${s['service_key'] ?? ''}',
                  style: GoogleFonts.jetBrainsMono(
                      fontSize: 11, color: Colors.grey)),
            ],
          ),
        ),
        CommonGridColumn(
          label: 'Category',
          width: 195,
          cellBuilder: (s) => Text('${s['category_title'] ?? '-'}',
              style: TextStyle(
                  fontWeight: FontWeight.w700, fontSize: 12, color: primary)),
        ),
        CommonGridColumn(
          label: 'Summary',
          width: 340,
          cellBuilder: (s) => Text('${s['short_desc'] ?? ''}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12, color: Colors.grey)),
        ),
        CommonGridColumn(
          label: 'Actions',
          width: 120,
          cellBuilder: (s) => Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_canUpdateWebsite)
                IconButton(
                  tooltip: 'Edit Service',
                  icon: const Icon(Icons.edit_outlined, size: 17),
                  onPressed: () => _editServiceDialog(s),
                ),
              if (_canDeleteWebsite)
                IconButton(
                  tooltip: 'Delete Service',
                  icon: const Icon(Icons.delete_outline,
                      size: 17, color: Color(0xFFEF4444)),
                  onPressed: () => _deleteEndpoint(
                    '/platform/website/services/${s['service_key']}',
                    '${s['name']}',
                  ),
                ),
            ],
          ),
        ),
      ],
      mobileCardBuilder: (_, s) => Card(
        margin: const EdgeInsets.only(bottom: 8),
        child: ListTile(
          title: Text('${s['name'] ?? ''}',
              style: const TextStyle(fontWeight: FontWeight.w700)),
          subtitle: Text('${s['category_title']} • ${s['short_desc']}'),
        ),
      ),
    );
  }

  Widget _buildIndustriesView(bool isDark, Color primary) {
    return CommonGrid<Map<String, dynamic>>(
      title: 'Target Industry Sectors (${_industries.length})',
      storageKey: 'cms_industries_grid',
      items: _industries,
      itemKey: (ind) => '${ind['industry_key'] ?? ind['title'] ?? ''}',
      loading: _loading,
      onRefresh: _load,
      rowHeight: 58,
      searchHint: 'Search industry name, sector description...',
      searchMatcher: (ind) =>
          '${ind['title'] ?? ''} ${ind['industry_key'] ?? ''} ${ind['short_desc'] ?? ''}',
      extraCommandActions: [
        if (_canCreateWebsite)
          PlatformPageHeader.primaryButton(
            onPressed: () => _editIndustryDialog(),
            icon: Icons.add_rounded,
            label: 'Add Industry',
          ),
      ],
      onRowTap: _canUpdateWebsite ? (ind) => _editIndustryDialog(ind) : null,
      columns: [
        CommonGridColumn(
          label: 'Industry / Sector',
          width: 245,
          compare: (a, b) =>
              '${a['title'] ?? ''}'.compareTo('${b['title'] ?? ''}'),
          cellBuilder: (ind) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text('${ind['title'] ?? ''}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontWeight: FontWeight.w700, fontSize: 13)),
              Text('${ind['industry_key'] ?? ''}',
                  style: GoogleFonts.jetBrainsMono(fontSize: 11, color: primary)),
            ],
          ),
        ),
        CommonGridColumn(
          label: 'Value Proposition',
          width: 480,
          cellBuilder: (ind) => Text('${ind['short_desc'] ?? ''}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12, color: Colors.grey)),
        ),
        CommonGridColumn(
          label: 'Actions',
          width: 120,
          cellBuilder: (ind) => Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_canUpdateWebsite)
                IconButton(
                  tooltip: 'Edit Industry',
                  icon: const Icon(Icons.edit_outlined, size: 17),
                  onPressed: () => _editIndustryDialog(ind),
                ),
              if (_canDeleteWebsite)
                IconButton(
                  tooltip: 'Delete Industry',
                  icon: const Icon(Icons.delete_outline,
                      size: 17, color: Color(0xFFEF4444)),
                  onPressed: () => _deleteEndpoint(
                    '/platform/website/industries/${ind['industry_key']}',
                    '${ind['title']}',
                  ),
                ),
            ],
          ),
        ),
      ],
      mobileCardBuilder: (_, ind) => Card(
        margin: const EdgeInsets.only(bottom: 8),
        child: ListTile(
          title: Text('${ind['title'] ?? ''}',
              style: const TextStyle(fontWeight: FontWeight.w700)),
          subtitle: Text('${ind['short_desc'] ?? ''}'),
        ),
      ),
    );
  }

  Widget _buildPortfolioView(bool isDark, Color primary) {
    return CommonGrid<Map<String, dynamic>>(
      title: 'Featured Portfolio Case Studies (${_portfolio.length})',
      storageKey: 'cms_portfolio_grid',
      items: _portfolio,
      itemKey: (p) => '${p['project_key'] ?? p['title'] ?? ''}',
      loading: _loading,
      onRefresh: _load,
      rowHeight: 58,
      searchHint: 'Search project title, category, description...',
      searchMatcher: (p) =>
          '${p['title'] ?? ''} ${p['category'] ?? ''} ${p['short_desc'] ?? ''}',
      extraCommandActions: [
        if (_canCreateWebsite)
          PlatformPageHeader.primaryButton(
            onPressed: () => _editPortfolioDialog(),
            icon: Icons.add_rounded,
            label: 'Add Project',
          ),
      ],
      onRowTap: _canUpdateWebsite ? (p) => _editPortfolioDialog(p) : null,
      columns: [
        CommonGridColumn(
          label: 'Project Title & Key',
          width: 245,
          compare: (a, b) =>
              '${a['title'] ?? ''}'.compareTo('${b['title'] ?? ''}'),
          cellBuilder: (p) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text('${p['title'] ?? ''}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontWeight: FontWeight.w700, fontSize: 13)),
              Text('${p['project_key'] ?? ''}',
                  style: GoogleFonts.jetBrainsMono(
                      fontSize: 11, color: Colors.grey)),
            ],
          ),
        ),
        CommonGridColumn(
          label: 'Category',
          width: 175,
          cellBuilder: (p) => Text('${p['category'] ?? '-'}',
              style: TextStyle(
                  fontWeight: FontWeight.w700, fontSize: 12, color: primary)),
        ),
        CommonGridColumn(
          label: 'Status',
          width: 115,
          cellBuilder: (p) => Align(
            alignment: Alignment.centerLeft,
            child: PlatformStatusBadge('${p['status'] ?? 'active'}'),
          ),
        ),
        CommonGridColumn(
          label: 'Summary',
          width: 280,
          cellBuilder: (p) => Text('${p['short_desc'] ?? ''}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12, color: Colors.grey)),
        ),
        CommonGridColumn(
          label: 'Actions',
          width: 120,
          cellBuilder: (p) => Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_canUpdateWebsite)
                IconButton(
                  tooltip: 'Edit Project',
                  icon: const Icon(Icons.edit_outlined, size: 17),
                  onPressed: () => _editPortfolioDialog(p),
                ),
              if (_canDeleteWebsite)
                IconButton(
                  tooltip: 'Delete Project',
                  icon: const Icon(Icons.delete_outline,
                      size: 17, color: Color(0xFFEF4444)),
                  onPressed: () => _deleteEndpoint(
                    '/platform/website/portfolio/${p['project_key']}',
                    '${p['title']}',
                  ),
                ),
            ],
          ),
        ),
      ],
      mobileCardBuilder: (_, p) => Card(
        margin: const EdgeInsets.only(bottom: 8),
        child: ListTile(
          title: Text('${p['title'] ?? ''} (${p['status'] ?? 'Live'})',
              style: const TextStyle(fontWeight: FontWeight.w700)),
          subtitle: Text('${p['category']} • ${p['short_desc']}'),
        ),
      ),
    );
  }

  Widget _buildBlogsLegalTab() {
    return PlatformBlogStudioPanel(
      blogs: _blogs,
      commentsSummary: _blogCommentsSummary,
      onAfterMutation: _afterMutation,
      onDeleteBlog: (endpoint, label) async {
        await _deleteEndpoint(endpoint, label);
        return true;
      },
      legalDocs: _legalDocs,
      faqs: _faqs,
      testimonials: _testimonials,
      onEditLegalDoc: _editLegalDocDialog,
      onEditFaq: ([f]) => _editFaqDialog(f),
      onDeleteFaq: (f) => _deleteEndpoint(
        '/platform/website/faqs/${f['faq_key']}',
        '${f['question']}',
      ),
      onEditTestimonial: ([t]) => _editTestimonialDialog(t),
      onDeleteTestimonial: (t) => _deleteEndpoint(
        '/platform/website/testimonials/${t['testimonial_key']}',
        '${t['author_name']}',
      ),
      onOpenRoute: (path) => context.go(path),
      canCreate: _canCreateWebsite,
      canUpdate: _canUpdateWebsite,
      canDelete: _canDeleteWebsite,
    );
  }

  Future<void> _editBookingRulesDialog(Map<String, dynamic> cfg) async {
    final tzCtrl =
        TextEditingController(text: '${cfg['timezone'] ?? 'Asia/Kolkata'}');
    final platCtrl = TextEditingController(
        text: '${cfg['platform'] ?? 'Google Meet / Zoom'}');
    final linkCtrl = TextEditingController(
        text: '${cfg['meeting_link_template'] ?? ''}');
    final slotsCtrl =
        TextEditingController(text: (cfg['slots'] as List? ?? []).join(', '));
    final purpCtrl = TextEditingController(
        text: (cfg['purposes'] as List? ?? []).join('\n'));
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Configure Booking Rules'),
        content: SizedBox(
          width: 520,
          child: SingleChildScrollView(
            padding: const EdgeInsets.only(top: 10),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                    controller: tzCtrl,
                    decoration: const InputDecoration(labelText: 'Timezone')),
                const SizedBox(height: 8),
                TextField(
                    controller: platCtrl,
                    decoration:
                        const InputDecoration(labelText: 'Meeting Platform')),
                const SizedBox(height: 8),
                TextField(
                    controller: linkCtrl,
                    decoration: const InputDecoration(
                        labelText: 'Default Meeting Link Template (optional)')),
                const SizedBox(height: 8),
                TextField(
                    controller: slotsCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(
                        labelText: 'Available Slots (comma separated)')),
                const SizedBox(height: 8),
                TextField(
                    controller: purpCtrl,
                    maxLines: 3,
                    decoration: const InputDecoration(
                        labelText: 'Meeting Purposes (one per line)')),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Save Rules')),
        ],
      ),
    );
    if (ok != true) return;
    await _saveSetting(
      'booking',
      {
        ...cfg,
        'timezone': tzCtrl.text.trim(),
        'platform': platCtrl.text.trim(),
        'meeting_link_template': linkCtrl.text.trim(),
        'slots': slotsCtrl.text
            .split(',')
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toList(),
        'purposes': purpCtrl.text
            .split('\n')
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toList(),
      },
      'Dynamic consultation meeting availability rules',
    );
  }

  Widget _buildBookingsTab() {
    final cfg = _settingMap('booking');
    final primary = Theme.of(context).colorScheme.primary;
    final bookingStatuses = SystemLookupService.instance
        .cachedCodes('DEMO_BOOKING_STATUS', platformMode: true);
    final slots = (cfg['slots'] as List? ?? []).map((e) => '$e').toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PlatformSectionCard(
          title: 'Live Availability Rules (${cfg['timezone'] ?? 'Asia/Kolkata'})',
          subtitle:
              'Meeting Platform: ${cfg['platform'] ?? 'Google Meet / Zoom'} • Bookings from /book-a-meeting/ appear in real time below.',
          trailing: [
            if (_canUpdateWebsite)
              FilledButton.tonalIcon(
                onPressed: () => _editBookingRulesDialog(cfg),
                icon: const Icon(Icons.edit_calendar_rounded, size: 17),
                label: const Text('Edit Slots & Rules'),
              ),
          ],
          child: Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (final sl in slots)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: primary.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: primary.withValues(alpha: 0.25)),
                  ),
                  child: Text(sl,
                      style: GoogleFonts.jetBrainsMono(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: primary)),
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Expanded(
          child: CommonGrid<Map<String, dynamic>>(
            title: 'Consultation & Demo Bookings (${_bookings.length})',
            storageKey: 'cms_bookings_grid',
            items: _bookings,
            itemKey: (b) => '${b['id'] ?? b['reference_number'] ?? ''}',
            loading: _loading,
            onRefresh: _load,
            rowHeight: 62,
            searchHint: 'Search booking ref, visitor name, email, purpose...',
            searchMatcher: (b) =>
                '${b['reference_number'] ?? ''} ${b['full_name'] ?? ''} ${b['email'] ?? ''} ${b['meeting_purpose'] ?? ''} ${b['discussion_notes'] ?? ''}',
            filters: [
              if (bookingStatuses.isNotEmpty)
                CommonGridFilter<Map<String, dynamic>>(
                  label: 'Status',
                  options: bookingStatuses,
                  filterFn: (b, opt) =>
                      '${b['status'] ?? 'confirmed'}' == opt,
                ),
            ],
            onRowTap: (b) => _showCmsDetailDialog(
              title: '${b['full_name'] ?? 'Visitor'} — Booking Details',
              subtitle:
                  '${b['reference_number'] ?? ''} • ${b['booking_date'] ?? ''} @ ${b['time_slot'] ?? ''}',
              fields: [
                MapEntry('Email', '${b['email'] ?? ''}'),
                MapEntry('Phone', '${b['phone'] ?? ''}'),
                MapEntry('Purpose', '${b['meeting_purpose'] ?? ''}'),
                MapEntry('Status', '${b['status'] ?? 'confirmed'}'),
                MapEntry(
                  'Booked At',
                  DateFormatter.formatDateTime(b['created_at'] ?? b['submitted_at'], fallback: '--'),
                ),
                MapEntry('Discussion Notes', '${b['discussion_notes'] ?? ''}'),
              ],
            ),
            columns: [
              CommonGridColumn(
                label: 'Ref & Visitor',
                width: 225,
                cellBuilder: (b) => Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text('${b['full_name'] ?? '-'}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontWeight: FontWeight.w700, fontSize: 13)),
                    Text(
                      '${b['reference_number'] ?? ''} • ${b['email'] ?? ''}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.jetBrainsMono(
                          fontSize: 11, color: primary),
                    ),
                  ],
                ),
              ),
              CommonGridColumn(
                label: 'Schedule (IST)',
                width: 175,
                compare: (a, b) => '${a['booking_date'] ?? ''}'
                    .compareTo('${b['booking_date'] ?? ''}'),
                cellBuilder: (b) => Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text('${b['booking_date'] ?? '-'}',
                        style: const TextStyle(
                            fontWeight: FontWeight.w700, fontSize: 12.5)),
                    Text('${b['time_slot'] ?? '-'}',
                        style: const TextStyle(
                            fontSize: 11, color: Colors.grey)),
                  ],
                ),
              ),
              CommonGridColumn(
                label: 'Booked At',
                width: 165,
                compare: (a, b) => '${a['created_at'] ?? ''}'
                    .compareTo('${b['created_at'] ?? ''}'),
                cellBuilder: (b) => _buildTimestampCell(b['created_at'] ?? b['submitted_at']),
              ),
              CommonGridColumn(
                label: 'Purpose & Notes',
                width: 300,
                cellBuilder: (b) => Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text('${b['meeting_purpose'] ?? '-'}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontWeight: FontWeight.w600, fontSize: 12)),
                    Text('${b['discussion_notes'] ?? ''}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style:
                            const TextStyle(fontSize: 11, color: Colors.grey)),
                  ],
                ),
              ),
              CommonGridColumn(
                label: 'Status',
                width: 175,
                cellBuilder: (b) => _canUpdateWebsite
                    ? AppSearchableDropdown<String>.fromMenuItems(
                        value: bookingStatuses.contains(b['status'])
                            ? '${b['status']}'
                            : (bookingStatuses.isNotEmpty
                                ? bookingStatuses.first
                                : 'confirmed'),
                        compact: true,
                        hint: 'Booking Status',
                        items: bookingStatuses
                            .map((st) =>
                                DropdownMenuItem(value: st, child: Text(st)))
                            .toList(),
                        onChanged: (v) {
                          if (v != null) {
                            _updateStatus(
                                '/platform/website/bookings/${b['id']}', v);
                          }
                        },
                      )
                    : PlatformStatusBadge('${b['status'] ?? 'confirmed'}'),
              ),
            ],
            mobileCardBuilder: (_, b) => Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                title: Text(
                    '${b['full_name']} • ${b['booking_date']} @ ${b['time_slot']}',
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text(
                    '${b['reference_number']} • ${b['meeting_purpose']} • ${b['email']}${(b['created_at'] ?? '').toString().isNotEmpty ? ' • Booked ${DateFormatter.formatShortDateTime(b['created_at'])}' : ''}'),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildEnquiriesTab() {
    final primary = Theme.of(context).colorScheme.primary;
    final enquiryStatuses = SystemLookupService.instance
        .cachedCodes('ENQUIRY_STATUS', platformMode: true);
    final projTypes = <String>[
      for (final e in _enquiries)
        if ('${e['project_type'] ?? ''}'.trim().isNotEmpty)
          '${e['project_type']}',
    ].toSet().toList()
      ..sort();

    return CommonGrid<Map<String, dynamic>>(
      title: 'Start-a-Project Leads & Structured Enquiries (${_enquiries.length})',
      storageKey: 'cms_project_enquiries_grid',
      items: _enquiries,
      itemKey: (e) => '${e['id'] ?? e['reference_number'] ?? ''}',
      loading: _loading,
      onRefresh: _load,
      rowHeight: 62,
      searchHint: 'Search reference, client, company, email, scope...',
      searchMatcher: (e) =>
          '${e['reference_number'] ?? ''} ${e['full_name'] ?? ''} ${e['company_name'] ?? ''} ${e['email'] ?? ''} ${e['project_type'] ?? ''} ${e['project_details'] ?? ''}',
      filters: [
        if (enquiryStatuses.isNotEmpty)
          CommonGridFilter<Map<String, dynamic>>(
            label: 'Status',
            options: enquiryStatuses,
            filterFn: (e, opt) => '${e['status'] ?? 'new'}' == opt,
          ),
        if (projTypes.isNotEmpty)
          CommonGridFilter<Map<String, dynamic>>(
            label: 'Type',
            options: projTypes,
            filterFn: (e, opt) => '${e['project_type'] ?? ''}' == opt,
          ),
      ],
      onRowTap: (e) => _showCmsDetailDialog(
        title: '${e['full_name'] ?? ''} — Project Enquiry',
        subtitle:
            '${e['reference_number'] ?? ''} • ${e['company_name'] ?? 'Individual'}',
        fields: [
          MapEntry('Email', '${e['email'] ?? ''}'),
          MapEntry('Phone', '${e['phone'] ?? ''}'),
          MapEntry('Project Type', '${e['project_type'] ?? ''}'),
          MapEntry(
              'Estimated Timeline', '${e['estimated_timeline'] ?? 'TBD'}'),
          MapEntry('Budget', '${e['budget_range'] ?? ''}'),
          MapEntry('Status', '${e['status'] ?? 'new'}'),
          MapEntry(
            'Received At',
            DateFormatter.formatDateTime(e['created_at'] ?? e['submitted_at'], fallback: '--'),
          ),
          MapEntry('Project Brief & Scope', '${e['project_details'] ?? ''}'),
        ],
      ),
      columns: [
        CommonGridColumn(
          label: 'Client & Reference',
          width: 245,
          cellBuilder: (e) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                '${e['full_name'] ?? ''} (${e['company_name'] ?? 'Individual'})',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style:
                    const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
              ),
              Text(
                '${e['reference_number'] ?? ''} • ${e['email'] ?? ''}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.jetBrainsMono(fontSize: 11, color: primary),
              ),
            ],
          ),
        ),
        CommonGridColumn(
          label: 'Project Type & Timeline',
          width: 215,
          cellBuilder: (e) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text('${e['project_type'] ?? '-'}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontWeight: FontWeight.w700, fontSize: 12.5)),
              Text('Timeline: ${e['estimated_timeline'] ?? 'TBD'}',
                  style: const TextStyle(fontSize: 11, color: Colors.grey)),
            ],
          ),
        ),
        CommonGridColumn(
          label: 'Scope Brief',
          width: 270,
          cellBuilder: (e) => Text('${e['project_details'] ?? ''}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12, color: Colors.grey)),
        ),
        CommonGridColumn(
          label: 'Received At',
          width: 175,
          compare: (a, b) => '${a['created_at'] ?? a['submitted_at'] ?? ''}'
              .compareTo('${b['created_at'] ?? b['submitted_at'] ?? ''}'),
          cellBuilder: (e) => _buildTimestampCell(e['created_at'] ?? e['submitted_at']),
        ),
        CommonGridColumn(
          label: 'Status',
          width: 175,
          cellBuilder: (e) => _canUpdateWebsite
              ? AppSearchableDropdown<String>.fromMenuItems(
                  value: enquiryStatuses.contains(e['status'])
                      ? '${e['status']}'
                      : (enquiryStatuses.isNotEmpty
                          ? enquiryStatuses.first
                          : 'new'),
                  compact: true,
                  hint: 'Enquiry Status',
                  items: enquiryStatuses
                      .map((st) => DropdownMenuItem(value: st, child: Text(st)))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) {
                      _updateStatus('/platform/website/enquiries/${e['id']}', v);
                    }
                  },
                )
              : PlatformStatusBadge('${e['status'] ?? 'new'}'),
        ),
      ],
      mobileCardBuilder: (_, e) => Card(
        margin: const EdgeInsets.only(bottom: 8),
        child: ListTile(
          title: Text('${e['full_name']} — ${e['project_type']}',
              style: const TextStyle(fontWeight: FontWeight.w700)),
          subtitle: Text(
              '${e['reference_number']} • ${e['email']}${(e['created_at'] ?? e['submitted_at'] ?? '').toString().isNotEmpty ? '\nReceived: ${DateFormatter.formatDateTime(e['created_at'] ?? e['submitted_at'])}' : ''}'),
        ),
      ),
    );
  }

  Future<void> _editCareersSettingsDialog(Map<String, dynamic> cs) async {
    final titleCtrl =
        TextEditingController(text: '${cs['culture_title'] ?? 'Life at SHAMIIT'}');
    final bodyCtrl =
        TextEditingController(text: '${cs['culture_body'] ?? ''}');
    final catsCtrl = TextEditingController(
        text: (cs['categories'] as List? ?? []).join(', '));
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Configure Public Careers Page Culture'),
        content: SizedBox(
          width: 520,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                  controller: titleCtrl,
                  decoration: const InputDecoration(labelText: 'Culture Title')),
              const SizedBox(height: 8),
              TextField(
                  controller: bodyCtrl,
                  maxLines: 3,
                  decoration:
                      const InputDecoration(labelText: 'Culture Narrative')),
              const SizedBox(height: 8),
              TextField(
                  controller: catsCtrl,
                  decoration: const InputDecoration(
                      labelText: 'Department Categories (comma separated)')),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Save')),
        ],
      ),
    );
    if (ok != true) return;
    await _saveSetting(
      'careers',
      {
        ...cs,
        'culture_title': titleCtrl.text.trim(),
        'culture_body': bodyCtrl.text.trim(),
        'categories': catsCtrl.text
            .split(',')
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toList(),
      },
      'Careers page culture, benefits, and recruitment hub configuration',
    );
  }

  Widget _buildCareersTab() {
    final cs = _settingMap('careers');
    final primary = Theme.of(context).colorScheme.primary;
    final cats = (cs['categories'] as List? ?? []).map((e) => '$e').toList();
    final activeCount = _careersSummary['active_public_jobs'] ?? 0;
    final totalCount = _careersSummary['total_jobs'] ?? 0;

    return ListView(
      padding: const EdgeInsets.fromLTRB(2, 4, 2, 24),
      children: [
        LayoutBuilder(
          builder: (context, c) {
            final cols = c.maxWidth >= 900 ? 3 : 1;
            final w = cols == 1 ? c.maxWidth : (c.maxWidth - 20) / cols;
            return Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                SizedBox(
                  width: w,
                  child: PlatformKpiCard(
                    label: 'Live Public Openings',
                    value: '$activeCount',
                    sublabel: 'Published from public.recruitment_jobs',
                    icon: Icons.public_rounded,
                    color: const Color(0xFF10B981),
                  ),
                ),
                SizedBox(
                  width: w,
                  child: PlatformKpiCard(
                    label: 'Total HR Job Records',
                    value: '$totalCount',
                    sublabel: 'HQ Institute synced cleanly',
                    icon: Icons.work_outline_rounded,
                    color: primary,
                  ),
                ),
                SizedBox(
                  width: w,
                  child: PlatformKpiCard(
                    label: 'Department Filters',
                    value: '${cats.length}',
                    sublabel: 'Displayed on public /careers/',
                    icon: Icons.category_outlined,
                    color: const Color(0xFF853BFF),
                  ),
                ),
              ],
            );
          },
        ),
        const SizedBox(height: 14),
        PlatformSectionCard(
          title: '${cs['culture_title'] ?? 'Life at SHAMIIT'} — Public Careers Copy',
          subtitle: 'Live culture headline, narrative & department filter tags shown on /careers/.',
          trailing: [
            OutlinedButton.icon(
              onPressed: () => context.go('/careers'),
              icon: const Icon(Icons.open_in_new_rounded, size: 16),
              label: const Text('Preview /careers/'),
            ),
            if (_canUpdateWebsite)
              FilledButton.tonalIcon(
                onPressed: () => _editCareersSettingsDialog(cs),
                icon: const Icon(Icons.edit_outlined, size: 16),
                label: const Text('Edit Culture & Departments'),
              ),
          ],
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${cs['culture_body'] ?? 'Build high-scale AI, cloud ERP, and developer infrastructure from Greater Noida.'}',
                style: const TextStyle(fontSize: 13.5, height: 1.45),
              ),
              if (cats.isNotEmpty) ...[
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    for (final cName in cats)
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: primary.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(cName,
                            style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: primary)),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 14),
        PlatformSectionCard(
          title: 'SHAMIIT HR & Recruitment Pipelines',
          subtitle: 'Single source of truth connected directly to HR Recruitment & Candidate Onboarding.',
          child: Wrap(
            spacing: 12,
            runSpacing: 10,
            children: [
              if (ref
                  .read(platformAuthProvider)
                  .canViewTab('platform.hr.recruitment.read'))
                FilledButton.icon(
                  onPressed: () => context.go('/platform/hr/recruitment'),
                  icon: const Icon(Icons.work_rounded, size: 17),
                  label: const Text('Open Full Recruitment Console'),
                ),
              if (ref.read(platformAuthProvider).canReadModule('hr'))
                OutlinedButton.icon(
                  onPressed: () => context.go('/platform/hr/overview'),
                  icon: const Icon(Icons.groups_rounded, size: 17),
                  label: const Text('HR Overview'),
                ),
              if (ref
                  .read(platformAuthProvider)
                  .canViewTab('platform.hr.onboarding.read'))
                OutlinedButton.icon(
                  onPressed: () => context.go('/platform/hr/onboarding'),
                  icon: const Icon(Icons.how_to_reg_rounded, size: 17),
                  label: const Text('Candidate Onboarding'),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _editSeoCompanyDialog(Map<String, dynamic> sc) async {
    final orgCtrl =
        TextEditingController(text: '${sc['organization_name'] ?? 'SHAMIIT'}');
    final legalCtrl = TextEditingController(
        text: '${sc['legal_name'] ?? 'Shami Innovation and Technologies LLP'}');
    final llpinCtrl = TextEditingController(text: '${sc['llpin'] ?? 'ABZ-3395'}');
    final descCtrl = TextEditingController(text: '${sc['description'] ?? ''}');
    final knowsCtrl = TextEditingController(
        text: (sc['knows_about'] as List? ?? []).join('\n'));
    final sameCtrl =
        TextEditingController(text: (sc['same_as'] as List? ?? []).join('\n'));
    final gVerCtrl = TextEditingController(
        text: '${sc['google_site_verification'] ?? ''}');
    final bVerCtrl =
        TextEditingController(text: '${sc['bing_site_verification'] ?? ''}');

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Search Engine & Company Schema (JSON-LD)'),
        content: SizedBox(
          width: 600,
          child: SingleChildScrollView(
            padding: const EdgeInsets.only(top: 10),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Expanded(
                        child: TextField(
                            controller: orgCtrl,
                            decoration: const InputDecoration(
                                labelText: 'Organization Brand Name'))),
                    const SizedBox(width: 10),
                    Expanded(
                        child: TextField(
                            controller: llpinCtrl,
                            decoration:
                                const InputDecoration(labelText: 'MCA LLPIN'))),
                  ],
                ),
                const SizedBox(height: 8),
                TextField(
                    controller: legalCtrl,
                    decoration:
                        const InputDecoration(labelText: 'Registered Legal Name')),
                const SizedBox(height: 8),
                TextField(
                    controller: descCtrl,
                    maxLines: 3,
                    decoration: const InputDecoration(
                        labelText: 'Company Knowledge Graph Description')),
                const SizedBox(height: 8),
                TextField(
                    controller: knowsCtrl,
                    maxLines: 4,
                    decoration: const InputDecoration(
                        labelText: 'Core Expertise Topics (knowsAbout, one per line)')),
                const SizedBox(height: 8),
                TextField(
                    controller: sameCtrl,
                    maxLines: 3,
                    decoration: const InputDecoration(
                        labelText: 'Official External Profiles (sameAs URLs, one per line)')),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                        child: TextField(
                            controller: gVerCtrl,
                            decoration: const InputDecoration(
                                labelText: 'Google Search Console Token'))),
                    const SizedBox(width: 10),
                    Expanded(
                        child: TextField(
                            controller: bVerCtrl,
                            decoration: const InputDecoration(
                                labelText: 'Bing Webmaster Token'))),
                  ],
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Save SEO Profile')),
        ],
      ),
    );
    if (ok != true) return;
    List<String> lines(String s) => s
        .split('\n')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    await _saveSetting(
      'seo_company',
      {
        ...sc,
        'organization_name': orgCtrl.text.trim(),
        'legal_name': legalCtrl.text.trim(),
        'llpin': llpinCtrl.text.trim(),
        'description': descCtrl.text.trim(),
        'knows_about': lines(knowsCtrl.text),
        'same_as': lines(sameCtrl.text),
        'google_site_verification': gVerCtrl.text.trim(),
        'bing_site_verification': bVerCtrl.text.trim(),
      },
      'Organization Schema.org JSON-LD fields and search engine verification codes',
    );
  }

  Widget _buildSeoTab() {
    final sc = _settingMap('seo_company');
    final primary = Theme.of(context).colorScheme.primary;
    final knowsList =
        (sc['knows_about'] as List? ?? []).map((e) => '$e').toList();
    final sameList = (sc['same_as'] as List? ?? []).map((e) => '$e').toList();
    final hasGoogle = '${sc['google_site_verification'] ?? ''}'.trim().isNotEmpty;
    final hasBing = '${sc['bing_site_verification'] ?? ''}'.trim().isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PlatformSectionCard(
          title: '24-Hour Public Cache, Disk Snapshots & Cloudflare CDN',
          subtitle:
              'Bots, sitemaps, feeds, and public website pages are cached for 24h (86,400s) and auto-purged on CMS edits. Trigger a manual purge & re-warm here anytime.',
          trailing: [
            if (_canUpdateWebsite)
              FilledButton.tonalIcon(
                onPressed: _purgingCache ? null : _purgePublicCache,
                icon: _purgingCache
                    ? const SizedBox(
                        width: 15,
                        height: 15,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.cleaning_services_rounded, size: 17),
                label: Text(_purgingCache
                    ? 'Clearing & Warming...'
                    : 'Clear Public Cache'),
              ),
          ],
          child: Wrap(
            spacing: 10,
            runSpacing: 6,
            children: [
              const Chip(
                avatar: Icon(Icons.timer_outlined, size: 16),
                label: Text('TTL: 24 Hours (86,400s)'),
                visualDensity: VisualDensity.compact,
              ),
              Chip(
                avatar: const Icon(Icons.bolt_rounded, size: 16),
                label: Text(
                  'Snapshots: ${_cacheStatus['disk_snapshots_count'] ?? 0} files (${(((_cacheStatus['disk_bytes'] ?? 0) as num) / 1024).toStringAsFixed(1)} KB)',
                ),
                visualDensity: VisualDensity.compact,
              ),
              Chip(
                avatar: Icon(
                  _cacheStatus['cloudflare_configured'] == true
                      ? Icons.cloud_done_rounded
                      : Icons.cloud_off_rounded,
                  size: 16,
                ),
                label: Text(
                  _cacheStatus['cloudflare_configured'] == true
                      ? 'Cloudflare Auto-Purge: Active'
                      : 'Cloudflare Purge: Vault Optional',
                ),
                visualDensity: VisualDensity.compact,
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        PlatformSectionCard(
          title:
              'Company Knowledge Graph & JSON-LD (${sc['organization_name'] ?? 'SHAMIIT'})',
          subtitle:
              'Powers SSR HTML + Schema.org JSON-LD (@Organization, @WebSite, @SoftwareApplication, @BlogPosting, @FAQPage) for Googlebot, Bing & AI crawlers.',
          trailing: [
            if (_canUpdateWebsite)
              FilledButton.tonalIcon(
                onPressed: () => _editSeoCompanyDialog(sc),
                icon: const Icon(Icons.travel_explore_rounded, size: 17),
                label: const Text('Configure Company SEO'),
              ),
          ],
          child: Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              PlatformStatusBadge(hasGoogle ? 'verified' : 'pending'),
              Text('Google Search Console',
                  style: TextStyle(
                      fontSize: 12,
                      color: hasGoogle ? const Color(0xFF10B981) : Colors.grey,
                      fontWeight: FontWeight.w600)),
              const SizedBox(width: 8),
              PlatformStatusBadge(hasBing ? 'verified' : 'pending'),
              Text('Bing Webmaster',
                  style: TextStyle(
                      fontSize: 12,
                      color: hasBing ? const Color(0xFF10B981) : Colors.grey,
                      fontWeight: FontWeight.w600)),
              const SizedBox(width: 8),
              Chip(
                label: Text('${knowsList.length} knowsAbout topics'),
                visualDensity: VisualDensity.compact,
              ),
              Chip(
                label: Text('${sameList.length} sameAs links'),
                visualDensity: VisualDensity.compact,
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Expanded(
          child: CommonGrid<Map<String, dynamic>>(
            title: 'Active 301 Redirect Mappings (${_redirects.length})',
            storageKey: 'cms_seo_redirects_grid',
            items: _redirects,
            itemKey: (r) => '${r['id'] ?? r['source_path'] ?? ''}',
            loading: _loading,
            onRefresh: _load,
            rowHeight: 54,
            searchHint: 'Search source path, target path, rationale...',
            searchMatcher: (r) =>
                '${r['source_path'] ?? ''} ${r['target_path'] ?? ''} ${r['rationale'] ?? ''}',
            extraCommandActions: [
              if (_canCreateWebsite)
                PlatformPageHeader.primaryButton(
                  onPressed: _addRedirectDialog,
                  icon: Icons.add_rounded,
                  label: 'Add Redirect',
                ),
            ],
            columns: [
              CommonGridColumn(
                label: 'Code',
                width: 95,
                cellBuilder: (r) => Align(
                  alignment: Alignment.centerLeft,
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                    decoration: BoxDecoration(
                      color: const Color(0xFF6366F1).withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text('${r['http_status'] ?? 301}',
                        style: GoogleFonts.jetBrainsMono(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                            color: const Color(0xFF6366F1))),
                  ),
                ),
              ),
              CommonGridColumn(
                label: 'Source Path',
                width: 245,
                compare: (a, b) => '${a['source_path'] ?? ''}'
                    .compareTo('${b['source_path'] ?? ''}'),
                cellBuilder: (r) => Text('${r['source_path'] ?? ''}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.jetBrainsMono(
                        fontSize: 12, fontWeight: FontWeight.w700)),
              ),
              CommonGridColumn(
                label: 'Target Path',
                width: 245,
                cellBuilder: (r) => Text('→ ${r['target_path'] ?? ''}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.jetBrainsMono(
                        fontSize: 12, color: primary)),
              ),
              CommonGridColumn(
                label: 'SEO Rationale',
                width: 260,
                cellBuilder: (r) => Text('${r['rationale'] ?? '-'}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12, color: Colors.grey)),
              ),
              CommonGridColumn(
                label: 'Actions',
                width: 95,
                cellBuilder: (r) => _canDeleteWebsite
                    ? IconButton(
                        tooltip: 'Delete Redirect',
                        icon: const Icon(Icons.delete_outline,
                            size: 17, color: Color(0xFFEF4444)),
                        onPressed: () => _deleteEndpoint(
                          '/platform/website/redirects/${r['id']}',
                          '${r['source_path']}',
                        ),
                      )
                    : const SizedBox.shrink(),
              ),
            ],
            mobileCardBuilder: (_, r) => Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                leading: Chip(label: Text('${r['http_status'] ?? 301}')),
                title: Text('${r['source_path']} → ${r['target_path']}',
                    style: const TextStyle(fontWeight: FontWeight.w600)),
                subtitle: Text('${r['rationale'] ?? ''}'),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
