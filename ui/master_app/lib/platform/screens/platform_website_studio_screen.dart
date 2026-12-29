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
  String? _error;

  String _productFilter = 'all';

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
      final res =
          await ApiService().get('/platform/website/overview', useCache: false);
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

  Widget _buildPagesTab() {
    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemCount: _pages.length,
      separatorBuilder: (_, __) => const SizedBox(height: 10),
      itemBuilder: (_, i) {
        final p = _pages[i];
        final slug = '${p['slug'] ?? '/'}';
        final clean = slug.length > 1 && slug.endsWith('/')
            ? slug.substring(0, slug.length - 1)
            : slug;
        final bannerShow = (p['sections_json'] is Map &&
                p['sections_json']['cta_banner'] is Map)
            ? p['sections_json']['cta_banner']['show'] != false
            : true;
        return Card(
          child: ListTile(
            leading: CircleAvatar(child: Text('${i + 1}')),
            title: Text('${p['nav_label']}  (${p['slug']})',
                style: GoogleFonts.outfit(fontWeight: FontWeight.w700)),
            subtitle: Text(
              '${p['hero_title']} ${p['hero_highlight'] ?? ''}\nSEO: ${p['seo_title']} • CTA Banner: ${bannerShow ? 'Enabled' : 'Hidden'}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            isThreeLine: true,
            trailing: Wrap(
              spacing: 8,
              children: [
                IconButton(
                  tooltip: 'Open Live Page',
                  onPressed: () => context.go(clean),
                  icon: const Icon(Icons.open_in_new_rounded, size: 18),
                ),
                if ('${p['page_key'] ?? ''}' == 'announcements' &&
                    ref.read(platformAuthProvider).canReadModule('announcements'))
                  FilledButton.tonalIcon(
                    onPressed: () => context.go('/platform/announcements?tab=2'),
                    icon: const Icon(Icons.campaign_outlined, size: 16),
                    label: const Text('CMS & Subscribers'),
                  ),
                if (_canUpdateWebsite)
                  FilledButton.tonalIcon(
                    onPressed: () => _editPageDialog(p),
                    icon: const Icon(Icons.edit_outlined, size: 16),
                    label: const Text('Configure'),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildProductsTab() {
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
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.spaceBetween,
            children: [
              Wrap(
                spacing: 8,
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
              if (_canCreateWebsite)
                FilledButton.icon(
                    onPressed: () => _editProductDialog(),
                    icon: const Icon(Icons.add, size: 17),
                    label: const Text('Add Product / Platform')),
            ],
          ),
        ),
        Expanded(
          child: ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: filtered.length,
            separatorBuilder: (_, __) => const SizedBox(height: 8),
            itemBuilder: (_, i) {
              final p = filtered[i];
              final isStore = p['is_purchasable'] == true ||
                  '${p['catalog_group'] ?? ''}' == 'store';
              final extUrl = '${p['external_url'] ?? ''}'.trim();
              final groupLabel = isStore
                  ? 'Store Purchasable'
                  : (extUrl.isNotEmpty
                      ? 'External: ${extUrl.replaceFirst(RegExp(r'^https?://'), '')} ↗'
                      : ('${p['catalog_group'] ?? ''}' == 'pipeline'
                          ? 'Pipeline / R&D'
                          : 'Dedicated Platform'));
              return Card(
                child: ListTile(
                  title: Text('${p['name']} — ${p['category']}',
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text(
                      '${p['short_desc']}\nRoute: ${p['href']}${extUrl.isNotEmpty ? ' • External: $extUrl' : ''}'),
                  isThreeLine: true,
                  trailing: Wrap(
                    spacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Chip(label: Text(groupLabel)),
                      Chip(label: Text('${p['status']}')),
                      if (_canUpdateWebsite)
                        IconButton(
                            tooltip: 'Edit',
                            icon: const Icon(Icons.edit_outlined),
                            onPressed: () => _editProductDialog(p)),
                      if (_canDeleteWebsite)
                        IconButton(
                            tooltip: 'Delete',
                            icon: const Icon(Icons.delete_outline,
                                color: Colors.redAccent),
                            onPressed: () => _deleteEndpoint(
                                '/platform/website/products/${p['product_key']}',
                                '${p['name']}')),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildStoreOrdersTab() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                  'Commercial Store Software SKUs (${_shopItems.length})',
                  style: GoogleFonts.outfit(
                      fontSize: 18, fontWeight: FontWeight.w800)),
            ),
            if (_canCreateWebsite)
              FilledButton.icon(
                onPressed: () => _editShopItemDialog(),
                icon: const Icon(Icons.add_rounded, size: 17),
                label: const Text('Add Store SKU'),
              ),
          ],
        ),
        const SizedBox(height: 8),
        ..._shopItems.map((s) => Card(
              child: ListTile(
                title: Text('${s['title'] ?? ''} (${s['sku'] ?? ''})',
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text(
                    'Product: ${s['product_key']} • ${s['edition'] ?? ''} • Sale ₹${s['sale_price_inr']} (Reg ₹${s['regular_price_inr']})'),
                trailing: Wrap(
                  spacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Chip(label: Text('${s['badge_text'] ?? 'Active'}')),
                    if (_canUpdateWebsite)
                      IconButton(
                        tooltip: 'Edit SKU',
                        icon: const Icon(Icons.edit_outlined),
                        onPressed: () => _editShopItemDialog(s),
                      ),
                    if (_canDeleteWebsite)
                      IconButton(
                        tooltip: 'Delete SKU',
                        icon: const Icon(Icons.delete_outline,
                            color: Colors.redAccent),
                        onPressed: () => _deleteEndpoint(
                            '/platform/website/shop/${s['sku']}',
                            '${s['title']} (${s['sku']})'),
                      ),
                  ],
                ),
              ),
            )),
        const SizedBox(height: 22),
        Text('Customer License Orders (${_shopOrders.length})',
            style:
                GoogleFonts.outfit(fontSize: 18, fontWeight: FontWeight.w800)),
        const SizedBox(height: 8),
        if (_shopOrders.isEmpty)
          const Card(
            child: ListTile(
              title: Text('No license orders submitted yet'),
              subtitle:
                  Text('Orders placed via /shop, /store and /cart appear here live.'),
            ),
          )
        else
          ..._shopOrders.map((o) {
            final curStatus = [
              'pending_verification',
              'paid',
              'payment_confirmed',
              'license_issued',
              'refund_requested',
              'refunded',
              'cancelled'
            ].contains(o['status'])
                ? '${o['status']}'
                : 'pending_verification';
            return Card(
              child: ListTile(
                title: Text(
                    '${o['order_ref'] ?? ''} • ${o['customer_name'] ?? ''} (₹${o['subtotal_inr'] ?? 0})',
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text(
                  [
                    '${o['customer_email'] ?? ''} • ${o['customer_phone'] ?? ''}',
                    if ((o['organization_name'] ?? '').toString().isNotEmpty) '${o['organization_name']}',
                    if ((o['license_key'] ?? '').toString().isNotEmpty) 'Key: ${o['license_key']}',
                    if ((o['refund_status'] ?? '').toString().isNotEmpty) 'Refund: ${o['refund_status']} (₹${o['refund_amount'] ?? o['subtotal_inr'] ?? 0})',
                  ].join(' • '),
                ),
                trailing: _canUpdateWebsite
                    ? Wrap(
                        spacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          OutlinedButton.icon(
                            icon: const Icon(Icons.vpn_key_outlined, size: 15),
                            label: const Text('Manage'),
                            onPressed: () => _openOrderManageDialog(o),
                          ),
                          AppSearchableDropdown<String>.fromMenuItems(
                            value: curStatus,
                            compact: true,
                            hint: 'Order Status',
                            items: SystemLookupService.instance
                                .cachedCodes(
                                  'ORDER_STATUS',
                                  platformMode: true,
                                )
                                .map((st) =>
                                    DropdownMenuItem(value: st, child: Text(st)))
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
                          ),
                        ],
                      )
                    : Chip(label: Text(curStatus)),
              ),
            );
          }),
      ],
    );
  }

  Widget _buildServicesTab() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text('Services (${_services.length})',
                style: GoogleFonts.outfit(
                    fontSize: 18, fontWeight: FontWeight.w800)),
            if (_canCreateWebsite)
              FilledButton.icon(
                onPressed: () => _editServiceDialog(),
                icon: const Icon(Icons.add_rounded, size: 17),
                label: const Text('Add Service'),
              ),
          ],
        ),
        const SizedBox(height: 8),
        ..._services.map((s) => Card(
              child: ListTile(
                title: Text('${s['name']}',
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text('${s['category_title']} • ${s['short_desc']}'),
                trailing: Wrap(
                  spacing: 4,
                  children: [
                    if (_canUpdateWebsite)
                      IconButton(
                        tooltip: 'Edit Service',
                        icon: const Icon(Icons.edit_outlined, size: 19),
                        onPressed: () => _editServiceDialog(s),
                      ),
                    if (_canDeleteWebsite)
                      IconButton(
                        tooltip: 'Delete Service',
                        icon: const Icon(Icons.delete_outline,
                            size: 19, color: Colors.redAccent),
                        onPressed: () => _deleteEndpoint(
                            '/platform/website/services/${s['service_key']}',
                            '${s['name']}'),
                      ),
                  ],
                ),
              ),
            )),
        const SizedBox(height: 20),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text('Industries (${_industries.length})',
                style: GoogleFonts.outfit(
                    fontSize: 18, fontWeight: FontWeight.w800)),
            if (_canCreateWebsite)
              OutlinedButton.icon(
                onPressed: () => _editIndustryDialog(),
                icon: const Icon(Icons.add_rounded, size: 17),
                label: const Text('Add Industry'),
              ),
          ],
        ),
        const SizedBox(height: 8),
        ..._industries.map((ind) => Card(
              child: ListTile(
                title: Text('${ind['title']}',
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text('${ind['short_desc']}'),
                trailing: Wrap(
                  spacing: 4,
                  children: [
                    if (_canUpdateWebsite)
                      IconButton(
                        tooltip: 'Edit Industry',
                        icon: const Icon(Icons.edit_outlined, size: 19),
                        onPressed: () => _editIndustryDialog(ind),
                      ),
                    if (_canDeleteWebsite)
                      IconButton(
                        tooltip: 'Delete Industry',
                        icon: const Icon(Icons.delete_outline,
                            size: 19, color: Colors.redAccent),
                        onPressed: () => _deleteEndpoint(
                            '/platform/website/industries/${ind['industry_key']}',
                            '${ind['title']}'),
                      ),
                  ],
                ),
              ),
            )),
        const SizedBox(height: 20),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text('Portfolio Projects (${_portfolio.length})',
                style: GoogleFonts.outfit(
                    fontSize: 18, fontWeight: FontWeight.w800)),
            if (_canCreateWebsite)
              OutlinedButton.icon(
                onPressed: () => _editPortfolioDialog(),
                icon: const Icon(Icons.add_rounded, size: 17),
                label: const Text('Add Project'),
              ),
          ],
        ),
        const SizedBox(height: 8),
        ..._portfolio.map((p) => Card(
              child: ListTile(
                title: Text('${p['title']} (${p['status'] ?? 'Live'})',
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text('${p['category']} • ${p['short_desc']}'),
                trailing: Wrap(
                  spacing: 4,
                  children: [
                    if (_canUpdateWebsite)
                      IconButton(
                        tooltip: 'Edit Project',
                        icon: const Icon(Icons.edit_outlined, size: 19),
                        onPressed: () => _editPortfolioDialog(p),
                      ),
                    if (_canDeleteWebsite)
                      IconButton(
                        tooltip: 'Delete Project',
                        icon: const Icon(Icons.delete_outline,
                            size: 19, color: Colors.redAccent),
                        onPressed: () => _deleteEndpoint(
                            '/platform/website/portfolio/${p['project_key']}',
                            '${p['title']}'),
                      ),
                  ],
                ),
              ),
            )),
      ],
    );
  }

  Widget _buildBlogsLegalTab() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        PlatformBlogStudioPanel(
          blogs: _blogs,
          commentsSummary: _blogCommentsSummary,
          onAfterMutation: _afterMutation,
          onDeleteBlog: (endpoint, label) async {
            await _deleteEndpoint(endpoint, label);
            return true;
          },
          canCreate: _canCreateWebsite,
          canUpdate: _canUpdateWebsite,
          canDelete: _canDeleteWebsite,
        ),
        const SizedBox(height: 24),
        const Divider(),
        const SizedBox(height: 18),
        Text('Governance & Legal Documents (${_legalDocs.length})',
            style:
                GoogleFonts.outfit(fontSize: 18, fontWeight: FontWeight.w800)),
        const SizedBox(height: 8),
        ..._legalDocs.map((d) => Card(
              child: ListTile(
                title: Text('${d['title'] ?? ''}',
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text(
                    '/${d['slug'] ?? ''} • ${d['badge'] ?? ''} • Effective ${d['effective_date'] ?? '2026'}'),
                trailing: _canUpdateWebsite
                    ? FilledButton.tonalIcon(
                        onPressed: () => _editLegalDocDialog(d),
                        icon: const Icon(Icons.edit_outlined, size: 16),
                        label: const Text('Edit Policy'),
                      )
                    : null,
              ),
            )),
        const SizedBox(height: 22),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text('Frequently Asked Questions (${_faqs.length})',
                style: GoogleFonts.outfit(
                    fontSize: 18, fontWeight: FontWeight.w800)),
            if (_canCreateWebsite)
              OutlinedButton.icon(
                onPressed: () => _editFaqDialog(),
                icon: const Icon(Icons.add_rounded, size: 17),
                label: const Text('Add FAQ'),
              ),
          ],
        ),
        const SizedBox(height: 8),
        ..._faqs.map((f) => Card(
              child: ListTile(
                title: Text('${f['question'] ?? ''}',
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text('${f['answer'] ?? ''}',
                    maxLines: 2, overflow: TextOverflow.ellipsis),
                trailing: Wrap(
                  spacing: 4,
                  children: [
                    if (_canUpdateWebsite)
                      IconButton(
                        tooltip: 'Edit FAQ',
                        icon: const Icon(Icons.edit_outlined, size: 19),
                        onPressed: () => _editFaqDialog(f),
                      ),
                    if (_canDeleteWebsite)
                      IconButton(
                        tooltip: 'Delete FAQ',
                        icon: const Icon(Icons.delete_outline,
                            size: 19, color: Colors.redAccent),
                        onPressed: () => _deleteEndpoint(
                            '/platform/website/faqs/${f['faq_key']}',
                            '${f['question']}'),
                      ),
                  ],
                ),
              ),
            )),
        const SizedBox(height: 22),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text('Client Testimonials (${_testimonials.length})',
                style: GoogleFonts.outfit(
                    fontSize: 18, fontWeight: FontWeight.w800)),
            if (_canCreateWebsite)
              OutlinedButton.icon(
                onPressed: () => _editTestimonialDialog(),
                icon: const Icon(Icons.add_rounded, size: 17),
                label: const Text('Add Testimonial'),
              ),
          ],
        ),
        const SizedBox(height: 8),
        ..._testimonials.map((t) => Card(
              child: ListTile(
                title: Text(
                    '${t['author_name'] ?? ''} — ${t['author_role'] ?? ''}',
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text('${t['quote'] ?? ''}',
                    maxLines: 2, overflow: TextOverflow.ellipsis),
                trailing: Wrap(
                  spacing: 4,
                  children: [
                    if (_canUpdateWebsite)
                      IconButton(
                        tooltip: 'Edit Testimonial',
                        icon: const Icon(Icons.edit_outlined, size: 19),
                        onPressed: () => _editTestimonialDialog(t),
                      ),
                    if (_canDeleteWebsite)
                      IconButton(
                        tooltip: 'Delete Testimonial',
                        icon: const Icon(Icons.delete_outline,
                            size: 19, color: Colors.redAccent),
                        onPressed: () => _deleteEndpoint(
                            '/platform/website/testimonials/${t['testimonial_key']}',
                            '${t['author_name']}'),
                      ),
                  ],
                ),
              ),
            )),
      ],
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
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                          'Live Availability Rules (${cfg['timezone'] ?? 'Asia/Kolkata'})',
                          style: GoogleFonts.outfit(
                              fontSize: 16, fontWeight: FontWeight.w800)),
                      const SizedBox(height: 6),
                      Text(
                          'Platform: ${cfg['platform'] ?? 'Google Meet / Zoom'} • Slots: ${(cfg['slots'] as List? ?? []).join(', ')}'),
                    ],
                  ),
                ),
                if (_canUpdateWebsite)
                  FilledButton.tonalIcon(
                    onPressed: () => _editBookingRulesDialog(cfg),
                    icon: const Icon(Icons.edit_calendar_rounded, size: 17),
                    label: const Text('Edit Slots & Rules'),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        if (_bookings.isEmpty)
          const Card(
              child: Padding(
                  padding: EdgeInsets.all(24),
                  child: Text(
                      'No meeting bookings yet. Real bookings from /book-a-meeting/ appear here automatically.')))
        else
          ..._bookings.map((b) => Card(
                child: ListTile(
                  title: Text(
                      '${b['full_name']} • ${b['booking_date']} @ ${b['time_slot']}',
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text(
                      '${b['reference_number']} • ${b['meeting_purpose']} • ${b['email']}\n${b['discussion_notes']}'),
                  isThreeLine: true,
                  trailing: _canUpdateWebsite
                      ? AppSearchableDropdown<String>.fromMenuItems(
                          value: '${b['status'] ?? 'confirmed'}',
                          compact: true,
                          hint: 'Booking Status',
                          items: SystemLookupService.instance
                              .cachedCodes(
                                'DEMO_BOOKING_STATUS',
                                platformMode: true,
                              )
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
                      : Chip(label: Text('${b['status'] ?? 'confirmed'}')),
                ),
              )),
      ],
    );
  }

  Widget _buildEnquiriesTab() {
    if (_enquiries.isEmpty) {
      return const Center(
          child: Text(
              'No structured project enquiries yet. Submissions from /start-a-project/ appear here.'));
    }
    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemCount: _enquiries.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (_, i) {
        final e = _enquiries[i];
        return Card(
          child: ListTile(
            title: Text(
                '${e['full_name']} (${e['company_name'] ?? 'Individual'}) — ${e['project_type']}',
                style: const TextStyle(fontWeight: FontWeight.w700)),
            subtitle: Text(
                '${e['reference_number']} • ${e['email']} • Timeline: ${e['estimated_timeline'] ?? 'TBD'}\n${e['project_details']}'),
            isThreeLine: true,
            trailing: _canUpdateWebsite
                ? AppSearchableDropdown<String>.fromMenuItems(
                    value: '${e['status'] ?? 'new'}',
                    compact: true,
                    hint: 'Enquiry Status',
                    items: SystemLookupService.instance
                        .cachedCodes(
                          'ENQUIRY_STATUS',
                          platformMode: true,
                        )
                        .map(
                            (st) => DropdownMenuItem(value: st, child: Text(st)))
                        .toList(),
                    onChanged: (v) {
                      if (v != null) {
                        _updateStatus(
                            '/platform/website/enquiries/${e['id']}', v);
                      }
                    },
                  )
                : Chip(label: Text('${e['status'] ?? 'new'}')),
          ),
        );
      },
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
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('SHAMIIT Careers & Recruitment Hub',
                    style: GoogleFonts.outfit(
                        fontSize: 20, fontWeight: FontWeight.w800)),
                const SizedBox(height: 8),
                Text(
                  'Your public /careers/ page reads real active postings live from `public.recruitment_jobs` (HQ Institute ID: 00000000-0000-0000-0000-000000000001). '
                  'No fake jobs are ever shown. Currently ${_careersSummary['active_public_jobs'] ?? 0} active public position(s) out of ${_careersSummary['total_jobs'] ?? 0} total job record(s).',
                ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 12,
                  runSpacing: 10,
                  children: [
                    if (ref.read(platformAuthProvider).canViewTab('platform.hr.recruitment.read'))
                      FilledButton.icon(
                        onPressed: () =>
                            context.go('/platform/hr/recruitment'),
                        icon: const Icon(Icons.work_rounded, size: 17),
                        label: const Text('Open Full Recruitment Console'),
                      ),
                    if (_canUpdateWebsite)
                      FilledButton.tonalIcon(
                        onPressed: () => _editCareersSettingsDialog(cs),
                        icon: const Icon(Icons.edit_outlined, size: 17),
                        label: const Text('Edit Culture & Departments'),
                      ),
                    if (ref.read(platformAuthProvider).canReadModule('hr'))
                      OutlinedButton.icon(
                        onPressed: () => context.go('/platform/hr/overview'),
                        icon: const Icon(Icons.groups_rounded, size: 17),
                        label: const Text('HR Overview'),
                      ),
                    if (ref.read(platformAuthProvider).canViewTab('platform.hr.onboarding.read'))
                      OutlinedButton.icon(
                        onPressed: () => context.go('/platform/hr/onboarding'),
                        icon: const Icon(Icons.how_to_reg_rounded, size: 17),
                        label: const Text('Onboarding'),
                      ),
                  ],
                ),
              ],
            ),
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
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                            'Company Knowledge Graph & Search Engine Profile (${sc['organization_name'] ?? 'SHAMIIT'})',
                            style: GoogleFonts.outfit(
                                fontSize: 15.5, fontWeight: FontWeight.w800)),
                        const SizedBox(height: 4),
                        Text(
                          'Powers SSR HTML + Schema.org JSON-LD (@Organization, @WebSite, @SoftwareApplication, @BlogPosting, @FAQPage) for Googlebot, Bing & AI crawlers.\n'
                          '${(sc['knows_about'] as List? ?? []).length} knowsAbout topics • ${(sc['same_as'] as List? ?? []).length} sameAs links',
                          style: const TextStyle(fontSize: 12.5, color: Colors.grey),
                        ),
                      ],
                    ),
                  ),
                  if (_canUpdateWebsite)
                    FilledButton.tonalIcon(
                      onPressed: () => _editSeoCompanyDialog(sc),
                      icon: const Icon(Icons.travel_explore_rounded, size: 17),
                      label: const Text('Configure Company SEO'),
                    ),
                ],
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: Row(
            children: [
              const Expanded(
                child: Text(
                    'Active 301 Redirect Mappings (Synced with SEO Sitemap & SSR)',
                    style: TextStyle(fontWeight: FontWeight.w700)),
              ),
              if (_canCreateWebsite)
                FilledButton.icon(
                    onPressed: _addRedirectDialog,
                    icon: const Icon(Icons.add, size: 17),
                    label: const Text('Add Redirect')),
            ],
          ),
        ),
        Expanded(
          child: ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: _redirects.length,
            separatorBuilder: (_, __) => const SizedBox(height: 8),
            itemBuilder: (_, i) {
              final r = _redirects[i];
              return Card(
                child: ListTile(
                  leading: Chip(label: Text('${r['http_status'] ?? 301}')),
                  title: Text('${r['source_path']}  →  ${r['target_path']}',
                      style: const TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Text('${r['rationale'] ?? ''}'),
                  trailing: _canDeleteWebsite
                      ? IconButton(
                          tooltip: 'Delete Redirect',
                          icon: const Icon(Icons.delete_outline,
                              color: Colors.redAccent),
                          onPressed: () => _deleteEndpoint(
                              '/platform/website/redirects/${r['id']}',
                              '${r['source_path']}'),
                        )
                      : null,
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
