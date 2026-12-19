import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shamiit_core/shamiit_core.dart';

/// Enterprise Website CMS, Bookings, Project Leads, Careers Control & SEO Studio.
/// Connects directly to `/api/platform/website/*` (Supabase PostgreSQL migration 034)
/// and links straight into the existing HR Recruitment Console (`/platform/hr/recruitment`).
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
  bool _loading = true;
  bool _saving = false;
  String? _error;

  List<Map<String, dynamic>> _pages = [];
  List<Map<String, dynamic>> _settings = [];
  List<Map<String, dynamic>> _products = [];
  List<Map<String, dynamic>> _services = [];
  List<Map<String, dynamic>> _industries = [];
  List<Map<String, dynamic>> _portfolio = [];
  List<Map<String, dynamic>> _redirects = [];
  List<Map<String, dynamic>> _enquiries = [];
  List<Map<String, dynamic>> _bookings = [];
  List<Map<String, dynamic>> _blogs = [];
  List<Map<String, dynamic>> _legalDocs = [];
  List<Map<String, dynamic>> _shopItems = [];
  List<Map<String, dynamic>> _shopOrders = [];
  Map<String, dynamic> _careersSummary = {};

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(
      length: 9,
      vsync: this,
      initialIndex: widget.initialTab.clamp(0, 8),
    );
    _load();
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await ApiService().get('/platform/website/overview', useCache: false);
      final data = Map<String, dynamic>.from(res['data'] as Map? ?? {});
      if (!mounted) return;
      List<Map<String, dynamic>> toList(String k) => (data[k] as List<dynamic>? ?? [])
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
        _redirects = toList('redirects');
        _enquiries = toList('project_enquiries');
        _bookings = toList('meeting_bookings');
        _blogs = toList('blogs');
        _legalDocs = toList('legal_docs');
        _shopItems = toList('shop_items');
        _shopOrders = toList('shop_orders');
        _careersSummary = Map<String, dynamic>.from(data['careers_summary'] as Map? ?? {});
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

  Future<void> _editPageDialog(Map<String, dynamic> page) async {
    final eyebrowCtrl = TextEditingController(text: '${page['eyebrow'] ?? ''}');
    final titleCtrl = TextEditingController(text: '${page['hero_title'] ?? ''}');
    final hlCtrl = TextEditingController(text: '${page['hero_highlight'] ?? ''}');
    final subCtrl = TextEditingController(text: '${page['hero_subtitle'] ?? ''}');
    final cta1Ctrl = TextEditingController(text: '${page['primary_cta_label'] ?? ''}');
    final cta1HrefCtrl = TextEditingController(text: '${page['primary_cta_href'] ?? ''}');
    final seoTitleCtrl = TextEditingController(text: '${page['seo_title'] ?? ''}');
    final seoDescCtrl = TextEditingController(text: '${page['seo_description'] ?? ''}');
    bool published = page['is_published'] != false;

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text('Edit Page: ${page['nav_label']} (${page['slug']})'),
          content: SizedBox(
            width: 560,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(controller: eyebrowCtrl, decoration: const InputDecoration(labelText: 'Hero Eyebrow')),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(child: TextField(controller: titleCtrl, decoration: const InputDecoration(labelText: 'Hero Headline'))),
                      const SizedBox(width: 10),
                      Expanded(child: TextField(controller: hlCtrl, decoration: const InputDecoration(labelText: 'Gradient Highlight'))),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(controller: subCtrl, maxLines: 2, decoration: const InputDecoration(labelText: 'Hero Subtitle')),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(child: TextField(controller: cta1Ctrl, decoration: const InputDecoration(labelText: 'Primary CTA Label'))),
                      const SizedBox(width: 10),
                      Expanded(child: TextField(controller: cta1HrefCtrl, decoration: const InputDecoration(labelText: 'Primary CTA URL'))),
                    ],
                  ),
                  const Divider(height: 24),
                  TextField(controller: seoTitleCtrl, decoration: const InputDecoration(labelText: 'SEO Title (<title>)')),
                  const SizedBox(height: 10),
                  TextField(controller: seoDescCtrl, maxLines: 3, decoration: const InputDecoration(labelText: 'SEO Meta Description')),
                  const SizedBox(height: 8),
                  SwitchListTile(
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
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Save Changes')),
          ],
        ),
      ),
    );
    if (saved != true) return;
    setState(() => _saving = true);
    try {
      await ApiService().put('/platform/website/pages/${page['page_key']}', {
        'eyebrow': eyebrowCtrl.text.trim(),
        'hero_title': titleCtrl.text.trim(),
        'hero_highlight': hlCtrl.text.trim(),
        'hero_subtitle': subCtrl.text.trim(),
        'primary_cta_label': cta1Ctrl.text.trim(),
        'primary_cta_href': cta1HrefCtrl.text.trim(),
        'seo_title': seoTitleCtrl.text.trim(),
        'seo_description': seoDescCtrl.text.trim(),
        'is_published': published,
      });
      if (mounted) showPlatformToast(context, 'Updated "${page['nav_label']}" in database.');
      await _load();
    } catch (e) {
      if (mounted) showPlatformToast(context, e.toString(), isError: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _editProductDialog([Map<String, dynamic>? existing]) async {
    final keyCtrl = TextEditingController(text: '${existing?['product_key'] ?? ''}');
    final nameCtrl = TextEditingController(text: '${existing?['name'] ?? ''}');
    final catCtrl = TextEditingController(text: '${existing?['category'] ?? ''}');
    final hrefCtrl = TextEditingController(text: '${existing?['href'] ?? '/products/'}');
    final shortCtrl = TextEditingController(text: '${existing?['short_desc'] ?? ''}');
    String status = '${existing?['status'] ?? 'Live'}';
    String tier = '${existing?['tier'] ?? 'flagship'}';
    bool active = existing?['is_active'] != false;

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(existing == null ? 'Add Website Product' : 'Edit Product: ${existing['name']}'),
          content: SizedBox(
            width: 520,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(controller: keyCtrl, enabled: existing == null, decoration: const InputDecoration(labelText: 'Product Key (slug)')),
                  const SizedBox(height: 10),
                  TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'Product Name')),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(child: TextField(controller: catCtrl, decoration: const InputDecoration(labelText: 'Category'))),
                      const SizedBox(width: 10),
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          initialValue: ['Live', 'In Development', 'R&D', 'Research', 'Archived'].contains(status) ? status : 'Live',
                          decoration: const InputDecoration(labelText: 'Status'),
                          items: const ['Live', 'In Development', 'R&D', 'Research', 'Archived']
                              .map((s) => DropdownMenuItem(value: s, child: Text(s)))
                              .toList(),
                          onChanged: (v) => setD(() => status = v ?? status),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(child: TextField(controller: hrefCtrl, decoration: const InputDecoration(labelText: 'Destination URL'))),
                      const SizedBox(width: 10),
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          initialValue: ['flagship', 'pipeline'].contains(tier) ? tier : 'flagship',
                          decoration: const InputDecoration(labelText: 'Tier'),
                          items: const [
                            DropdownMenuItem(value: 'flagship', child: Text('Flagship')),
                            DropdownMenuItem(value: 'pipeline', child: Text('Pipeline')),
                          ],
                          onChanged: (v) => setD(() => tier = v ?? tier),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(controller: shortCtrl, maxLines: 2, decoration: const InputDecoration(labelText: 'Short Description')),
                  SwitchListTile(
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
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Save Product')),
          ],
        ),
      ),
    );
    if (saved != true) return;
    try {
      await ApiService().post('/platform/website/products', {
        'product_key': keyCtrl.text.trim(),
        'name': nameCtrl.text.trim(),
        'category': catCtrl.text.trim(),
        'status': status,
        'tier': tier,
        'href': hrefCtrl.text.trim(),
        'short_desc': shortCtrl.text.trim(),
        'is_active': active,
      });
      if (mounted) showPlatformToast(context, 'Product saved.');
      await _load();
    } catch (e) {
      if (mounted) showPlatformToast(context, e.toString(), isError: true);
    }
  }

  Future<void> _updateStatus(String endpoint, String status, {String? link}) async {
    try {
      await ApiService().put(endpoint, {
        'status': status,
        if (link != null) 'meeting_link': link,
      });
      if (mounted) showPlatformToast(context, 'Status updated to $status.');
      await _load();
    } catch (e) {
      if (mounted) showPlatformToast(context, e.toString(), isError: true);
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
              TextField(controller: srcCtrl, decoration: const InputDecoration(labelText: 'Source Path (e.g. /old-slug/)')),
              const SizedBox(height: 10),
              TextField(controller: dstCtrl, decoration: const InputDecoration(labelText: 'Target Path (e.g. /new-slug/)')),
              const SizedBox(height: 10),
              TextField(controller: noteCtrl, decoration: const InputDecoration(labelText: 'SEO Rationale')),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Save Redirect')),
        ],
      ),
    );
    if (ok != true || srcCtrl.text.trim().isEmpty || dstCtrl.text.trim().isEmpty) return;
    try {
      await ApiService().post('/platform/website/redirects', {
        'source_path': srcCtrl.text.trim(),
        'target_path': dstCtrl.text.trim(),
        'http_status': 301,
        'rationale': noteCtrl.text.trim(),
        'is_active': true,
      });
      if (mounted) showPlatformToast(context, 'Redirect saved.');
      await _load();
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
          title: 'Website CMS, Bookings & Careers Studio',
          subtitle: 'Configure all 10 SHAMIIT public pages, products, services, meeting slots, project leads, careers & SEO redirects from Supabase.',
          icon: Icons.web_rounded,
          isLoading: _loading || _saving,
          onRefresh: _load,
          actions: [
            PlatformPageHeader.secondaryButton(
              context: context,
              onPressed: () => context.go('/platform/hr/recruitment'),
              icon: Icons.work_outline_rounded,
              label: 'Manage Jobs',
            ),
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
                SizedBox(width: w, child: PlatformKpiCard(label: 'Dynamic Pages', value: '${_pages.length}', sublabel: 'Multi-page SEO screens', icon: Icons.web_rounded, color: primary)),
                SizedBox(width: w, child: PlatformKpiCard(label: 'Products / Services', value: '${_products.length} / ${_services.length}', sublabel: 'Flagship, pipeline & catalog', icon: Icons.layers_rounded, color: const Color(0xFF853BFF))),
                SizedBox(width: w, child: PlatformKpiCard(label: 'Project Enquiries', value: '${_enquiries.length}', sublabel: 'Start a Project leads', icon: Icons.rocket_launch_rounded, color: const Color(0xFF0EA5E9))),
                SizedBox(width: w, child: PlatformKpiCard(label: 'Meeting Bookings', value: '${_bookings.length}', sublabel: 'Live IST slot reservations', icon: Icons.event_available_rounded, color: const Color(0xFF10B981))),
                SizedBox(width: w, child: PlatformKpiCard(label: 'Live Public Jobs', value: '$activeJobs', sublabel: 'Synced with HR Recruitment', icon: Icons.badge_rounded, color: const Color(0xFFF59E0B))),
              ],
            );
          },
        ),
        const SizedBox(height: 12),
      ],
      tabBar: PlatformTabBar(
        controller: _tabCtrl,
        tabs: const [
          PlatformTabItem('Pages (10)', icon: Icons.web_asset_rounded),
          PlatformTabItem('Products', icon: Icons.view_in_ar_rounded),
          PlatformTabItem('Services & Sectors', icon: Icons.design_services_rounded),
          PlatformTabItem('Meeting Bookings', icon: Icons.calendar_month_rounded),
          PlatformTabItem('Project Enquiries', icon: Icons.assignment_rounded),
          PlatformTabItem('Blogs & Legal', icon: Icons.article_outlined),
          PlatformTabItem('Store & Orders', icon: Icons.storefront_outlined),
          PlatformTabItem('Careers Control', icon: Icons.work_history_rounded),
          PlatformTabItem('SEO & Redirects', icon: Icons.alt_route_rounded),
        ],
      ),
      body: TabBarView(
        controller: _tabCtrl,
        children: [
          _buildPagesTab(),
          _buildProductsTab(),
          _buildServicesTab(),
          _buildBookingsTab(),
          _buildEnquiriesTab(),
          _buildBlogsLegalTab(),
          _buildStoreOrdersTab(),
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
        return Card(
          child: ListTile(
            leading: CircleAvatar(child: Text('${i + 1}')),
            title: Text('${p['nav_label']}  (${p['slug']})', style: GoogleFonts.outfit(fontWeight: FontWeight.w700)),
            subtitle: Text('${p['hero_title']} ${p['hero_highlight'] ?? ''}\nSEO: ${p['seo_title']}', maxLines: 2, overflow: TextOverflow.ellipsis),
            isThreeLine: true,
            trailing: FilledButton.tonalIcon(
              onPressed: () => _editPageDialog(p),
              icon: const Icon(Icons.edit_outlined, size: 16),
              label: const Text('Configure'),
            ),
          ),
        );
      },
    );
  }

  Widget _buildProductsTab() {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Row(
            children: [
              const Spacer(),
              FilledButton.icon(onPressed: () => _editProductDialog(), icon: const Icon(Icons.add, size: 17), label: const Text('Add Product')),
            ],
          ),
        ),
        Expanded(
          child: ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: _products.length,
            separatorBuilder: (_, __) => const SizedBox(height: 8),
            itemBuilder: (_, i) {
              final p = _products[i];
              return Card(
                child: ListTile(
                  title: Text('${p['name']} — ${p['category']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text('${p['short_desc']}  •  URL: ${p['href']}'),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Chip(label: Text('${p['status']}')),
                      const SizedBox(width: 8),
                      IconButton(icon: const Icon(Icons.edit_outlined), onPressed: () => _editProductDialog(p)),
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

  Widget _buildServicesTab() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text('Services (${_services.length})', style: GoogleFonts.outfit(fontSize: 18, fontWeight: FontWeight.w800)),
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
                title: Text('${s['name']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text('${s['category_title']} • ${s['short_desc']}'),
                trailing: IconButton(
                  tooltip: 'Edit Service',
                  icon: const Icon(Icons.edit_outlined, size: 19),
                  onPressed: () => _editServiceDialog(s),
                ),
              ),
            )),
        const SizedBox(height: 20),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text('Industries (${_industries.length})', style: GoogleFonts.outfit(fontSize: 18, fontWeight: FontWeight.w800)),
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
                title: Text('${ind['title']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text('${ind['short_desc']}'),
                trailing: IconButton(
                  tooltip: 'Edit Industry',
                  icon: const Icon(Icons.edit_outlined, size: 19),
                  onPressed: () => _editIndustryDialog(ind),
                ),
              ),
            )),
        const SizedBox(height: 20),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text('Portfolio Projects (${_portfolio.length})', style: GoogleFonts.outfit(fontSize: 18, fontWeight: FontWeight.w800)),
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
                title: Text('${p['title']} (${p['status'] ?? 'Live'})', style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text('${p['category']} • ${p['short_desc']}'),
                trailing: IconButton(
                  tooltip: 'Edit Project',
                  icon: const Icon(Icons.edit_outlined, size: 19),
                  onPressed: () => _editPortfolioDialog(p),
                ),
              ),
            )),
      ],
    );
  }

  Future<void> _editServiceDialog([Map<String, dynamic>? existing]) async {
    final keyCtrl = TextEditingController(text: '${existing?['service_key'] ?? ''}');
    final catSlugCtrl = TextEditingController(text: '${existing?['category_slug'] ?? 'software-engineering'}');
    final catTitleCtrl = TextEditingController(text: '${existing?['category_title'] ?? 'Software Engineering'}');
    final nameCtrl = TextEditingController(text: '${existing?['name'] ?? ''}');
    final descCtrl = TextEditingController(text: '${existing?['short_desc'] ?? ''}');
    final hrefCtrl = TextEditingController(text: '${existing?['target_href'] ?? '/solutions/'}');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(existing == null ? 'Add Website Service' : 'Edit Service: ${existing['name']}'),
        content: SizedBox(
          width: 480,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(controller: keyCtrl, enabled: existing == null, decoration: const InputDecoration(labelText: 'Service Key (slug)')),
                const SizedBox(height: 8),
                TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'Service Name')),
                const SizedBox(height: 8),
                TextField(controller: catTitleCtrl, decoration: const InputDecoration(labelText: 'Category Title')),
                const SizedBox(height: 8),
                TextField(controller: catSlugCtrl, decoration: const InputDecoration(labelText: 'Category Slug')),
                const SizedBox(height: 8),
                TextField(controller: descCtrl, maxLines: 2, decoration: const InputDecoration(labelText: 'Short Description')),
                const SizedBox(height: 8),
                TextField(controller: hrefCtrl, decoration: const InputDecoration(labelText: 'Target URL')),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Save')),
        ],
      ),
    );
    if (ok != true || keyCtrl.text.trim().isEmpty || nameCtrl.text.trim().isEmpty) return;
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
      if (mounted) showPlatformToast(context, 'Service saved to Supabase.');
      await _load();
    } catch (e) {
      if (mounted) showPlatformToast(context, e.toString(), isError: true);
    }
  }

  Future<void> _editIndustryDialog([Map<String, dynamic>? existing]) async {
    final keyCtrl = TextEditingController(text: '${existing?['industry_key'] ?? ''}');
    final titleCtrl = TextEditingController(text: '${existing?['title'] ?? ''}');
    final descCtrl = TextEditingController(text: '${existing?['short_desc'] ?? ''}');
    final solCtrl = TextEditingController(text: '${existing?['solutions_text'] ?? ''}');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(existing == null ? 'Add Industry Sector' : 'Edit Industry: ${existing['title']}'),
        content: SizedBox(
          width: 480,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: keyCtrl, enabled: existing == null, decoration: const InputDecoration(labelText: 'Industry Key (slug)')),
              const SizedBox(height: 8),
              TextField(controller: titleCtrl, decoration: const InputDecoration(labelText: 'Title')),
              const SizedBox(height: 8),
              TextField(controller: descCtrl, maxLines: 2, decoration: const InputDecoration(labelText: 'Summary')),
              const SizedBox(height: 8),
              TextField(controller: solCtrl, maxLines: 2, decoration: const InputDecoration(labelText: 'Solutions Approach')),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Save')),
        ],
      ),
    );
    if (ok != true || keyCtrl.text.trim().isEmpty || titleCtrl.text.trim().isEmpty) return;
    try {
      await ApiService().post('/platform/website/industries', {
        'industry_key': keyCtrl.text.trim(),
        'title': titleCtrl.text.trim(),
        'short_desc': descCtrl.text.trim(),
        'solutions_text': solCtrl.text.trim(),
        'is_active': true,
      });
      if (mounted) showPlatformToast(context, 'Industry updated in Supabase.');
      await _load();
    } catch (e) {
      if (mounted) showPlatformToast(context, e.toString(), isError: true);
    }
  }

  Future<void> _editPortfolioDialog([Map<String, dynamic>? existing]) async {
    final keyCtrl = TextEditingController(text: '${existing?['project_key'] ?? ''}');
    final titleCtrl = TextEditingController(text: '${existing?['title'] ?? ''}');
    final catCtrl = TextEditingController(text: '${existing?['category'] ?? 'Products'}');
    final statusCtrl = TextEditingController(text: '${existing?['status'] ?? 'Live'}');
    final descCtrl = TextEditingController(text: '${existing?['short_desc'] ?? ''}');
    final urlCtrl = TextEditingController(text: '${existing?['case_study_url'] ?? '/products/'}');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(existing == null ? 'Add Portfolio Project' : 'Edit Portfolio: ${existing['title']}'),
        content: SizedBox(
          width: 480,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(controller: keyCtrl, enabled: existing == null, decoration: const InputDecoration(labelText: 'Project Key (slug)')),
                const SizedBox(height: 8),
                TextField(controller: titleCtrl, decoration: const InputDecoration(labelText: 'Project Title')),
                const SizedBox(height: 8),
                TextField(controller: catCtrl, decoration: const InputDecoration(labelText: 'Category')),
                const SizedBox(height: 8),
                TextField(controller: statusCtrl, decoration: const InputDecoration(labelText: 'Status (Live, In Development, R&D)')),
                const SizedBox(height: 8),
                TextField(controller: descCtrl, maxLines: 2, decoration: const InputDecoration(labelText: 'Short Description')),
                const SizedBox(height: 8),
                TextField(controller: urlCtrl, decoration: const InputDecoration(labelText: 'Case Study / Product URL')),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Save')),
        ],
      ),
    );
    if (ok != true || keyCtrl.text.trim().isEmpty || titleCtrl.text.trim().isEmpty) return;
    try {
      await ApiService().post('/platform/website/portfolio', {
        'project_key': keyCtrl.text.trim(),
        'title': titleCtrl.text.trim(),
        'category': catCtrl.text.trim(),
        'status': statusCtrl.text.trim(),
        'short_desc': descCtrl.text.trim(),
        'case_study_url': urlCtrl.text.trim(),
        'is_active': true,
      });
      if (mounted) showPlatformToast(context, 'Portfolio project saved.');
      await _load();
    } catch (e) {
      if (mounted) showPlatformToast(context, e.toString(), isError: true);
    }
  }

  Widget _buildBookingsTab() {
    final bookingSetting = _settings.firstWhere((s) => s['setting_key'] == 'booking', orElse: () => {'value_json': {}});
    final cfg = Map<String, dynamic>.from(bookingSetting['value_json'] as Map? ?? {});
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Live Availability Rules (${cfg['timezone'] ?? 'Asia/Kolkata'})', style: GoogleFonts.outfit(fontSize: 16, fontWeight: FontWeight.w800)),
                const SizedBox(height: 6),
                Text('Platform: ${cfg['platform'] ?? 'Google Meet / Zoom'} • Slots: ${(cfg['slots'] as List? ?? []).join(', ')}'),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        if (_bookings.isEmpty)
          const Card(child: Padding(padding: EdgeInsets.all(24), child: Text('No meeting bookings yet. Real bookings from /book-a-meeting/ appear here automatically.')))
        else
          ..._bookings.map((b) => Card(
                child: ListTile(
                  title: Text('${b['full_name']} • ${b['booking_date']} @ ${b['time_slot']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text('${b['reference_number']} • ${b['meeting_purpose']} • ${b['email']}\n${b['discussion_notes']}'),
                  isThreeLine: true,
                  trailing: DropdownButton<String>(
                    value: ['pending', 'confirmed', 'rescheduled', 'completed', 'cancelled'].contains(b['status']) ? '${b['status']}' : 'confirmed',
                    items: const ['pending', 'confirmed', 'rescheduled', 'completed', 'cancelled']
                        .map((st) => DropdownMenuItem(value: st, child: Text(st)))
                        .toList(),
                    onChanged: (v) {
                      if (v != null) _updateStatus('/platform/website/bookings/${b['id']}', v);
                    },
                  ),
                ),
              )),
      ],
    );
  }

  Widget _buildEnquiriesTab() {
    if (_enquiries.isEmpty) {
      return const Center(child: Text('No structured project enquiries yet. Submissions from /start-a-project/ appear here.'));
    }
    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemCount: _enquiries.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (_, i) {
        final e = _enquiries[i];
        return Card(
          child: ListTile(
            title: Text('${e['full_name']} (${e['company_name'] ?? 'Individual'}) — ${e['project_type']}', style: const TextStyle(fontWeight: FontWeight.w700)),
            subtitle: Text('${e['reference_number']} • ${e['email']} • Timeline: ${e['estimated_timeline'] ?? 'TBD'}\n${e['project_details']}'),
            isThreeLine: true,
            trailing: DropdownButton<String>(
              value: ['new', 'reviewing', 'proposal_sent', 'won', 'archived'].contains(e['status']) ? '${e['status']}' : 'new',
              items: const ['new', 'reviewing', 'proposal_sent', 'won', 'archived']
                  .map((st) => DropdownMenuItem(value: st, child: Text(st)))
                  .toList(),
              onChanged: (v) {
                if (v != null) _updateStatus('/platform/website/enquiries/${e['id']}', v);
              },
            ),
          ),
        );
      },
    );
  }

  Widget _buildBlogsLegalTab() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text('Published Blog & Research Posts (${_blogs.length})',
            style: GoogleFonts.outfit(fontSize: 18, fontWeight: FontWeight.w800)),
        const SizedBox(height: 8),
        ..._blogs.map((b) => Card(
              child: ListTile(
                title: Text('${b['title'] ?? ''}',
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text(
                    '/blog/${b['slug'] ?? ''} • ${b['category'] ?? ''} • ${b['read_time'] ?? ''}'),
                trailing: Chip(
                    label: Text(b['is_published'] == false ? 'Draft' : 'Published')),
              ),
            )),
        const SizedBox(height: 22),
        Text('Governance & Legal Documents (${_legalDocs.length})',
            style: GoogleFonts.outfit(fontSize: 18, fontWeight: FontWeight.w800)),
        const SizedBox(height: 8),
        ..._legalDocs.map((d) => Card(
              child: ListTile(
                title: Text('${d['title'] ?? ''}',
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text('/${d['slug'] ?? ''} • ${d['badge'] ?? ''}'),
                trailing: Text('Effective ${d['effective_date'] ?? '2026'}'),
              ),
            )),
      ],
    );
  }

  Widget _buildStoreOrdersTab() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text('Software Store Licenses (${_shopItems.length})',
            style: GoogleFonts.outfit(fontSize: 18, fontWeight: FontWeight.w800)),
        const SizedBox(height: 8),
        ..._shopItems.map((s) => Card(
              child: ListTile(
                title: Text('${s['title'] ?? ''} (${s['sku'] ?? ''})',
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text(
                    '${s['edition'] ?? ''} • Sale ₹${s['sale_price_inr']} (Reg ₹${s['regular_price_inr']})'),
                trailing: Chip(label: Text('${s['badge_text'] ?? 'Active'}')),
              ),
            )),
        const SizedBox(height: 22),
        Text('Customer License Orders (${_shopOrders.length})',
            style: GoogleFonts.outfit(fontSize: 18, fontWeight: FontWeight.w800)),
        const SizedBox(height: 8),
        if (_shopOrders.isEmpty)
          const Card(
            child: ListTile(
              title: Text('No license orders submitted yet'),
              subtitle: Text('Orders placed via /shop and /cart will appear here live.'),
            ),
          )
        else
          ..._shopOrders.map((o) => Card(
                child: ListTile(
                  title: Text(
                      '${o['order_ref'] ?? ''} • ${o['customer_name'] ?? ''} (₹${o['subtotal_inr'] ?? 0})',
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text(
                      '${o['customer_email'] ?? ''} • ${o['customer_phone'] ?? ''} • ${o['organization_name'] ?? ''}'),
                  trailing: DropdownButton<String>(
                    value: [
                      'pending_verification',
                      'payment_confirmed',
                      'license_issued',
                      'cancelled'
                    ].contains(o['status'])
                        ? '${o['status']}'
                        : 'pending_verification',
                    items: const [
                      'pending_verification',
                      'payment_confirmed',
                      'license_issued',
                      'cancelled'
                    ]
                        .map((st) => DropdownMenuItem(value: st, child: Text(st)))
                        .toList(),
                    onChanged: (v) {
                      if (v != null) {
                        _updateStatus('/platform/website/shop-orders/${o['id']}', v);
                      }
                    },
                  ),
                ),
              )),
      ],
    );
  }

  Widget _buildCareersTab() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('SHAMIIT Careers & Recruitment Hub', style: GoogleFonts.outfit(fontSize: 20, fontWeight: FontWeight.w800)),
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
                    FilledButton.icon(
                      onPressed: () => context.go('/platform/hr/recruitment'),
                      icon: const Icon(Icons.work_rounded, size: 17),
                      label: const Text('Open Full Recruitment Console'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => context.go('/platform/hr/overview'),
                      icon: const Icon(Icons.groups_rounded, size: 17),
                      label: const Text('HR Overview'),
                    ),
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

  Widget _buildSeoTab() {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Row(
            children: [
              const Text('Active 301 Redirect Mappings (Synced with Migration 033)', style: TextStyle(fontWeight: FontWeight.w700)),
              const Spacer(),
              FilledButton.icon(onPressed: _addRedirectDialog, icon: const Icon(Icons.add, size: 17), label: const Text('Add Redirect')),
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
                  title: Text('${r['source_path']}  →  ${r['target_path']}', style: const TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Text('${r['rationale'] ?? ''}'),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
