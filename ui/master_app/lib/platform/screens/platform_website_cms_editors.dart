import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shamiit_core/shamiit_core.dart';

/// Dedicated Global Header, Mega-Nav CTA, Conversion Banner & 5-Column Footer
/// visual editor for SHAMIIT's Website CMS Studio.
class WebsiteHeaderFooterStudioTab extends StatefulWidget {
  final Map<String, dynamic> headerSettings;
  final Map<String, dynamic> footerSettings;
  final Map<String, dynamic> globalSettings;
  final Future<void> Function(
      String key, Map<String, dynamic> valueJson, String desc) onSaveSetting;
  final VoidCallback onPreviewPublic;
  final bool canUpdate;

  const WebsiteHeaderFooterStudioTab({
    super.key,
    required this.headerSettings,
    required this.footerSettings,
    required this.globalSettings,
    required this.onSaveSetting,
    required this.onPreviewPublic,
    this.canUpdate = true,
  });

  @override
  State<WebsiteHeaderFooterStudioTab> createState() =>
      _WebsiteHeaderFooterStudioTabState();
}

class _WebsiteHeaderFooterStudioTabState
    extends State<WebsiteHeaderFooterStudioTab> {
  bool _saving = false;

  // Header fields
  late TextEditingController _brandCtrl;
  late TextEditingController _legalSubCtrl;
  late TextEditingController _portalLblCtrl;
  late TextEditingController _portalRouteCtrl;
  late TextEditingController _ctaLblCtrl;
  late TextEditingController _ctaRouteCtrl;
  late TextEditingController _navSolCtrl;
  late TextEditingController _navStoreCtrl;
  late TextEditingController _navProdCtrl;
  late TextEditingController _navIndCtrl;
  late TextEditingController _navPortCtrl;
  late TextEditingController _navAboutCtrl;
  late TextEditingController _navContactCtrl;
  bool _showStoreTab = true;
  bool _showCartIcon = true;
  List<Map<String, dynamic>> _customNavLinks = [];

  // Footer + Global fields
  late TextEditingController _legalNameCtrl;
  late TextEditingController _llpinCtrl;
  late TextEditingController _taglineCtrl;
  late TextEditingController _descCtrl;
  late TextEditingController _quickTitleCtrl;
  late TextEditingController _prodTitleCtrl;
  late TextEditingController _connectTitleCtrl;
  late TextEditingController _socialTitleCtrl;
  late TextEditingController _locationCtrl;
  late TextEditingController _llpinLabelCtrl;
  late TextEditingController _emailCtrl;
  late TextEditingController _phoneCtrl;
  late TextEditingController _whatsappCtrl;
  late TextEditingController _copyrightCtrl;

  // Default Global CTA Banner
  bool _showBanner = true;
  late TextEditingController _banTitleCtrl;
  late TextEditingController _banHlCtrl;
  late TextEditingController _banSubCtrl;
  late TextEditingController _banBtnCtrl;
  late TextEditingController _banRouteCtrl;

  List<Map<String, dynamic>> _quickLinks = [];
  List<Map<String, dynamic>> _productLinks = [];
  List<Map<String, dynamic>> _legalLinks = [];
  List<Map<String, dynamic>> _socials = [];

  @override
  void initState() {
    super.initState();
    _initControllers();
  }

  @override
  void didUpdateWidget(covariant WebsiteHeaderFooterStudioTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.headerSettings != widget.headerSettings ||
        oldWidget.footerSettings != widget.footerSettings ||
        oldWidget.globalSettings != widget.globalSettings) {
      _disposeControllers();
      _initControllers();
    }
  }

  List<Map<String, dynamic>> _cloneList(
      dynamic raw, List<Map<String, dynamic>> fallback) {
    if (raw is List && raw.isNotEmpty) {
      return raw
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    }
    return fallback.map((e) => Map<String, dynamic>.from(e)).toList();
  }

  void _initControllers() {
    final h = widget.headerSettings;
    final f = widget.footerSettings;
    final g = widget.globalSettings;
    final nav = h['nav_labels'] is Map
        ? Map<String, dynamic>.from(h['nav_labels'] as Map)
        : const <String, dynamic>{};
    final ban = f['default_cta_banner'] is Map
        ? Map<String, dynamic>.from(f['default_cta_banner'] as Map)
        : const <String, dynamic>{};

    _brandCtrl =
        TextEditingController(text: '${h['brand_name'] ?? f['brand_name'] ?? 'SHAMIIT'}');
    _legalSubCtrl = TextEditingController(
        text: '${h['legal_subtitle'] ?? g['legal_name'] ?? 'Shami Innovation and Technologies LLP'}');
    _portalLblCtrl = TextEditingController(text: '${h['portal_label'] ?? 'Portal'}');
    _portalRouteCtrl = TextEditingController(text: '${h['portal_route'] ?? '/login'}');
    _ctaLblCtrl = TextEditingController(text: '${h['cta_label'] ?? 'Start a Project'}');
    _ctaRouteCtrl = TextEditingController(text: '${h['cta_route'] ?? '/start-a-project'}');
    _navSolCtrl = TextEditingController(text: '${nav['solutions'] ?? 'Solutions'}');
    _navStoreCtrl = TextEditingController(text: '${nav['store'] ?? 'Store'}');
    _navProdCtrl = TextEditingController(text: '${nav['products'] ?? 'Products'}');
    _navIndCtrl = TextEditingController(text: '${nav['industries'] ?? 'Industries'}');
    _navPortCtrl = TextEditingController(text: '${nav['portfolio'] ?? 'Portfolio'}');
    _navAboutCtrl = TextEditingController(text: '${nav['about'] ?? 'About'}');
    _navContactCtrl = TextEditingController(text: '${nav['contact'] ?? 'Contact'}');
    _showStoreTab = h['show_store_tab'] != false;
    _showCartIcon = h['show_cart_icon'] != false;
    _customNavLinks = _cloneList(h['custom_links'], const []);

    _legalNameCtrl = TextEditingController(
        text: '${f['legal_name'] ?? g['legal_name'] ?? 'Shami Innovation and Technologies LLP'}');
    _llpinCtrl = TextEditingController(text: '${g['llpin'] ?? 'ABZ-3395'}');
    _taglineCtrl = TextEditingController(
        text: '${f['tagline'] ?? g['tagline'] ?? 'Imagine Beyond Imagination.\nEngineer Beyond Expectations.'}');
    _descCtrl = TextEditingController(
        text: '${f['description'] ?? 'Engineering intelligent software, AI automation, enterprise platforms and proprietary digital products from Greater Noida, India.'}');
    _quickTitleCtrl =
        TextEditingController(text: '${f['quick_links_title'] ?? 'Quick Links'}');
    _prodTitleCtrl =
        TextEditingController(text: '${f['product_links_title'] ?? 'Platforms & Store'}');
    _connectTitleCtrl =
        TextEditingController(text: '${f['connect_title'] ?? 'Connect'}');
    _socialTitleCtrl =
        TextEditingController(text: '${f['social_title'] ?? 'Follow Us'}');
    _locationCtrl = TextEditingController(
        text: '${f['location'] ?? g['location_full'] ?? 'Greater Noida, Uttar Pradesh, India'}');
    _llpinLabelCtrl = TextEditingController(
        text: '${f['llpin_label'] ?? 'MCA Registered LLP | LLPIN: ${g['llpin'] ?? 'ABZ-3395'}'}');
    _emailCtrl = TextEditingController(text: '${f['email'] ?? g['email'] ?? 'info@shamiit.com'}');
    _phoneCtrl = TextEditingController(
        text: '${f['phone'] ?? g['phone_display'] ?? '+91 95484 50539'}');
    _whatsappCtrl = TextEditingController(
        text: '${g['whatsapp_href'] ?? 'https://wa.me/919548450539'}');
    _copyrightCtrl = TextEditingController(
        text: '${f['copyright_text'] ?? '© 2026 Shami Innovation and Technologies LLP (SHAMIIT). All rights reserved.'}');

    _showBanner = ban['show'] != false;
    _banTitleCtrl =
        TextEditingController(text: '${ban['title'] ?? 'Have a bold idea? '}');
    _banHlCtrl =
        TextEditingController(text: '${ban['highlight'] ?? 'Let’s engineer it.'}');
    _banSubCtrl = TextEditingController(
        text: '${ban['subtitle'] ?? 'From concept to scalable product, we turn your vision into real, high-impact digital solutions.'}');
    _banBtnCtrl =
        TextEditingController(text: '${ban['button_label'] ?? 'Start a Project'}');
    _banRouteCtrl =
        TextEditingController(text: '${ban['button_route'] ?? '/start-a-project'}');

    _quickLinks = _cloneList(f['quick_links'], const [
      {'label': 'Solutions', 'route': '/solutions'},
      {'label': 'Software Store', 'route': '/shop'},
      {'label': 'All Products', 'route': '/products'},
      {'label': 'Industries', 'route': '/industries'},
      {'label': 'Portfolio', 'route': '/portfolio'},
      {'label': 'About Us', 'route': '/about'},
      {'label': 'Blogs & Insights', 'route': '/blog'},
      {'label': 'Careers', 'route': '/careers'},
      {'label': 'FAQ', 'route': '/faq'},
      {'label': 'Contact', 'route': '/contact'},
    ]);
    _productLinks = _cloneList(f['product_links'], const [
      {'label': 'Apna School (Store)', 'route': '/apna-school', 'external': false},
      {'label': 'Meri Gym (Store)', 'route': '/meri-gym', 'external': false},
      {'label': 'Apni Coaching (Store)', 'route': '/apni-coaching', 'external': false},
      {'label': 'EduSHAMIIT Cloud ERP', 'route': '/school-erp', 'external': false},
      {'label': 'Kisan Mitra', 'route': '/kisan-mitra', 'external': false},
      {'label': 'Offcampuscareer ↗', 'route': 'https://offcampuscareer.com', 'external': true},
      {'label': 'Parth AI (R&D)', 'route': '/parth-ai', 'external': false},
      {'label': 'Desktop Games', 'route': '/desktop-games', 'external': false},
    ]);
    _legalLinks = _cloneList(f['legal_links'], const [
      {'label': 'Privacy Policy', 'route': '/privacy-policy'},
      {'label': 'App Privacy Policy', 'route': '/app-privacy-policy'},
      {'label': 'Terms & Conditions', 'route': '/terms-of-service'},
      {'label': 'Refund Policy', 'route': '/refund-policy'},
      {'label': 'Disclaimer', 'route': '/disclaimer'},
      {'label': 'Testimonials', 'route': '/testimonial'},
      {'label': 'Cart', 'route': '/cart'},
      {'label': 'Partner Login', 'route': '/login'},
    ]);
    _socials = _cloneList(f['socials'] ?? g['socials'], const [
      {'name': 'LinkedIn', 'href': 'https://www.linkedin.com/company/shamiit', 'icon': 'linkedin'},
      {'name': 'YouTube', 'href': 'https://www.youtube.com/@shamiitltd', 'icon': 'youtube'},
      {'name': 'Facebook', 'href': 'https://www.facebook.com/shamiit', 'icon': 'facebook'},
      {'name': 'WhatsApp', 'href': 'https://wa.me/919548450539', 'icon': 'whatsapp'},
    ]);
  }

  void _disposeControllers() {
    for (final c in [
      _brandCtrl,
      _legalSubCtrl,
      _portalLblCtrl,
      _portalRouteCtrl,
      _ctaLblCtrl,
      _ctaRouteCtrl,
      _navSolCtrl,
      _navStoreCtrl,
      _navProdCtrl,
      _navIndCtrl,
      _navPortCtrl,
      _navAboutCtrl,
      _navContactCtrl,
      _legalNameCtrl,
      _llpinCtrl,
      _taglineCtrl,
      _descCtrl,
      _quickTitleCtrl,
      _prodTitleCtrl,
      _connectTitleCtrl,
      _socialTitleCtrl,
      _locationCtrl,
      _llpinLabelCtrl,
      _emailCtrl,
      _phoneCtrl,
      _whatsappCtrl,
      _copyrightCtrl,
      _banTitleCtrl,
      _banHlCtrl,
      _banSubCtrl,
      _banBtnCtrl,
      _banRouteCtrl,
    ]) {
      c.dispose();
    }
  }

  @override
  void dispose() {
    _disposeControllers();
    super.dispose();
  }

  Future<void> _saveHeader() async {
    setState(() => _saving = true);
    try {
      await widget.onSaveSetting(
        'header',
        {
          'brand_name': _brandCtrl.text.trim(),
          'legal_subtitle': _legalSubCtrl.text.trim(),
          'show_store_tab': _showStoreTab,
          'show_cart_icon': _showCartIcon,
          'portal_label': _portalLblCtrl.text.trim(),
          'portal_route': _portalRouteCtrl.text.trim(),
          'cta_label': _ctaLblCtrl.text.trim(),
          'cta_route': _ctaRouteCtrl.text.trim(),
          'nav_labels': {
            'solutions': _navSolCtrl.text.trim(),
            'store': _navStoreCtrl.text.trim(),
            'products': _navProdCtrl.text.trim(),
            'industries': _navIndCtrl.text.trim(),
            'portfolio': _navPortCtrl.text.trim(),
            'about': _navAboutCtrl.text.trim(),
            'contact': _navContactCtrl.text.trim(),
          },
          'custom_links': _customNavLinks,
        },
        'Dynamic public header navigation labels, Store tab visibility, and CTA settings',
      );
      if (mounted) showPlatformToast(context, 'Header & Navigation saved live.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _saveFooterAndGlobal() async {
    setState(() => _saving = true);
    try {
      final footerPayload = {
        'brand_name': _brandCtrl.text.trim(),
        'legal_name': _legalNameCtrl.text.trim(),
        'tagline': _taglineCtrl.text.trim(),
        'description': _descCtrl.text.trim(),
        'quick_links_title': _quickTitleCtrl.text.trim(),
        'quick_links': _quickLinks,
        'product_links_title': _prodTitleCtrl.text.trim(),
        'product_links': _productLinks,
        'connect_title': _connectTitleCtrl.text.trim(),
        'location': _locationCtrl.text.trim(),
        'llpin_label': _llpinLabelCtrl.text.trim(),
        'email': _emailCtrl.text.trim(),
        'phone': _phoneCtrl.text.trim(),
        'social_title': _socialTitleCtrl.text.trim(),
        'socials': _socials,
        'legal_links': _legalLinks,
        'copyright_text': _copyrightCtrl.text.trim(),
        'default_cta_banner': {
          'show': _showBanner,
          'title': _banTitleCtrl.text,
          'highlight': _banHlCtrl.text,
          'subtitle': _banSubCtrl.text.trim(),
          'button_label': _banBtnCtrl.text.trim(),
          'button_route': _banRouteCtrl.text.trim(),
        },
      };
      await widget.onSaveSetting(
        'footer',
        footerPayload,
        'Dynamic public website 5-column footer, links, socials & default conversion banner',
      );

      final mergedGlobal = {
        ...widget.globalSettings,
        'brand': _brandCtrl.text.trim(),
        'legal_name': _legalNameCtrl.text.trim(),
        'llpin': _llpinCtrl.text.trim(),
        'tagline': _taglineCtrl.text.trim(),
        'location_full': _locationCtrl.text.trim(),
        'email': _emailCtrl.text.trim(),
        'phone_display': _phoneCtrl.text.trim(),
        'whatsapp_href': _whatsappCtrl.text.trim(),
        'socials': _socials,
      };
      await widget.onSaveSetting(
        'global',
        mergedGlobal,
        'Global SHAMIIT corporate branding & contact synchronization',
      );
      if (mounted) {
        showPlatformToast(
            context, 'Footer, Conversion Banner & Contact Details saved live.');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _editLinkDialog(
    List<Map<String, dynamic>> targetList, {
    int? index,
    bool allowExternalToggle = true,
  }) async {
    final existing = index != null ? targetList[index] : null;
    final lblCtrl = TextEditingController(text: '${existing?['label'] ?? ''}');
    final routeCtrl =
        TextEditingController(text: '${existing?['route'] ?? '/'}');
    bool external = existing?['external'] == true;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(existing == null ? 'Add Link' : 'Edit Link'),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              padding: const EdgeInsets.only(top: 10),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                      controller: lblCtrl,
                      decoration: const InputDecoration(labelText: 'Link Label')),
                  const SizedBox(height: 10),
                  TextField(
                      controller: routeCtrl,
                      decoration: const InputDecoration(
                          labelText: 'Route or URL (e.g. /shop or https://offcampuscareer.com)')),
                  if (allowExternalToggle) ...[
                    const SizedBox(height: 8),
                    AppGradientSwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Open External Website in New Tab'),
                      value: external,
                      onChanged: (v) => setD(() => external = v),
                    ),
                  ],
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
      ),
    );
    if (ok != true || lblCtrl.text.trim().isEmpty) return;
    final item = {
      'label': lblCtrl.text.trim(),
      'route': routeCtrl.text.trim().isEmpty ? '/' : routeCtrl.text.trim(),
      if (allowExternalToggle) 'external': external,
    };
    setState(() {
      if (index != null) {
        targetList[index] = item;
      } else {
        targetList.add(item);
      }
    });
  }

  Future<void> _editSocialDialog({int? index}) async {
    final existing = index != null ? _socials[index] : null;
    final nameCtrl = TextEditingController(text: '${existing?['name'] ?? ''}');
    final hrefCtrl =
        TextEditingController(text: '${existing?['href'] ?? 'https://'}');
    String icon = '${existing?['icon'] ?? 'linkedin'}';
    await SystemLookupService.instance
        .ensureLoaded(platformMode: true)
        .catchError((_) {});
    final iconsList = SystemLookupService.instance
        .cachedCodes('SOCIAL_ICON', platformMode: true);
    if (!mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(existing == null ? 'Add Social Link' : 'Edit Social Link'),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              padding: const EdgeInsets.only(top: 10),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                      controller: nameCtrl,
                      decoration: const InputDecoration(labelText: 'Platform Name')),
                  const SizedBox(height: 10),
                  AppSearchableDropdownFormField<String>.fromMenuItems(
                    initialValue: iconsList.contains(icon) ? icon : (iconsList.isNotEmpty ? iconsList.first : 'globe'),
                    decoration: const InputDecoration(labelText: 'Icon'),
                    items: iconsList
                        .map((e) => DropdownMenuItem(value: e, child: Text(e)))
                        .toList(),
                    onChanged: (v) => setD(() => icon = v ?? icon),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                      controller: hrefCtrl,
                      decoration: const InputDecoration(labelText: 'Profile URL')),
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
      ),
    );
    if (ok != true || nameCtrl.text.trim().isEmpty) return;
    final item = {
      'name': nameCtrl.text.trim(),
      'icon': icon,
      'href': hrefCtrl.text.trim(),
    };
    setState(() {
      if (index != null) {
        _socials[index] = item;
      } else {
        _socials.add(item);
      }
    });
  }

  Widget _linkCollectionEditor({
    required String title,
    required String subtitle,
    required List<Map<String, dynamic>> list,
    bool allowExternal = true,
  }) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
            color: Theme.of(context).dividerColor.withValues(alpha: 0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title,
                        style: GoogleFonts.outfit(
                            fontSize: 14.5, fontWeight: FontWeight.w800)),
                    Text(subtitle,
                        style: const TextStyle(fontSize: 12, color: Colors.grey)),
                  ],
                ),
              ),
              if (widget.canUpdate)
                FilledButton.tonalIcon(
                  onPressed: () =>
                      _editLinkDialog(list, allowExternalToggle: allowExternal),
                  icon: const Icon(Icons.add_rounded, size: 16),
                  label: const Text('Add Link'),
                ),
            ],
          ),
          const SizedBox(height: 10),
          if (list.isEmpty)
            const Text('No links configured yet.',
                style: TextStyle(fontSize: 12.5, color: Colors.grey))
          else
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: List.generate(list.length, (i) {
                final it = list[i];
                final ext = it['external'] == true;
                return InputChip(
                  label: Text('${it['label']} (${it['route']})${ext ? ' ↗' : ''}'),
                  onPressed: widget.canUpdate
                      ? () => _editLinkDialog(list,
                          index: i, allowExternalToggle: allowExternal)
                      : null,
                  onDeleted: widget.canUpdate
                      ? () => setState(() => list.removeAt(i))
                      : null,
                );
              }),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        // 1. TOP HEADER & STORE NAV STUDIO
        Card(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Public Header, Navigation & Store Tab',
                              style: GoogleFonts.outfit(
                                  fontSize: 18, fontWeight: FontWeight.w800)),
                          const Text(
                            'Control top-bar brand text, Store tab visibility, dropdown labels, Portal link, and primary CTA button.',
                            style: TextStyle(fontSize: 12.5, color: Colors.grey),
                          ),
                        ],
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: widget.onPreviewPublic,
                      icon: const Icon(Icons.open_in_new_rounded, size: 16),
                      label: const Text('View Public Website'),
                    ),
                    if (widget.canUpdate) ...[
                      const SizedBox(width: 8),
                      FilledButton.icon(
                        onPressed: _saving ? null : _saveHeader,
                        icon: const Icon(Icons.save_outlined, size: 17),
                        label: const Text('Save Header'),
                      ),
                    ],
                  ],
                ),
                const Divider(height: 24),
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    SizedBox(
                        width: 240,
                        child: TextField(
                            controller: _brandCtrl,
                            decoration: const InputDecoration(
                                labelText: 'Header Brand Name'))),
                    SizedBox(
                        width: 340,
                        child: TextField(
                            controller: _legalSubCtrl,
                            decoration: const InputDecoration(
                                labelText: 'Legal Entity Subtitle'))),
                    SizedBox(
                        width: 180,
                        child: TextField(
                            controller: _portalLblCtrl,
                            decoration: const InputDecoration(
                                labelText: 'Portal Button Label'))),
                    SizedBox(
                        width: 200,
                        child: TextField(
                            controller: _portalRouteCtrl,
                            decoration: const InputDecoration(
                                labelText: 'Portal Route'))),
                    SizedBox(
                        width: 220,
                        child: TextField(
                            controller: _ctaLblCtrl,
                            decoration: const InputDecoration(
                                labelText: 'Primary CTA Label'))),
                    SizedBox(
                        width: 220,
                        child: TextField(
                            controller: _ctaRouteCtrl,
                            decoration: const InputDecoration(
                                labelText: 'Primary CTA Route'))),
                  ],
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 24,
                  children: [
                    SizedBox(
                      width: 300,
                      child: AppGradientSwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Show "Store" Tab in Top Navbar'),
                        subtitle: const Text(
                            'Dedicated tab for purchasable software & licenses'),
                        value: _showStoreTab,
                        onChanged: (v) => setState(() => _showStoreTab = v),
                      ),
                    ),
                    SizedBox(
                      width: 260,
                      child: AppGradientSwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Show Cart Icon in Header'),
                        value: _showCartIcon,
                        onChanged: (v) => setState(() => _showCartIcon = v),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text('Navigation Tab Labels',
                    style: GoogleFonts.outfit(
                        fontSize: 13.5, fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    SizedBox(width: 150, child: TextField(controller: _navSolCtrl, decoration: const InputDecoration(labelText: 'Solutions Tab'))),
                    SizedBox(width: 150, child: TextField(controller: _navStoreCtrl, decoration: const InputDecoration(labelText: 'Store Tab'))),
                    SizedBox(width: 150, child: TextField(controller: _navProdCtrl, decoration: const InputDecoration(labelText: 'Products Tab'))),
                    SizedBox(width: 150, child: TextField(controller: _navIndCtrl, decoration: const InputDecoration(labelText: 'Industries Tab'))),
                    SizedBox(width: 150, child: TextField(controller: _navPortCtrl, decoration: const InputDecoration(labelText: 'Portfolio Tab'))),
                    SizedBox(width: 150, child: TextField(controller: _navAboutCtrl, decoration: const InputDecoration(labelText: 'About Tab'))),
                    SizedBox(width: 150, child: TextField(controller: _navContactCtrl, decoration: const InputDecoration(labelText: 'Contact Tab'))),
                  ],
                ),
                const SizedBox(height: 14),
                _linkCollectionEditor(
                  title: 'Extra Custom Header Navigation Links',
                  subtitle: 'Append additional internal or external items to the top navigation bar.',
                  list: _customNavLinks,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 18),

        // 2. FOOTER & GLOBAL CONVERSION BANNER STUDIO
        Card(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Global Footer, Contact Info & Conversion Banner',
                              style: GoogleFonts.outfit(
                                  fontSize: 18, fontWeight: FontWeight.w800)),
                          const Text(
                            'Every column, link, external platform URL, legal policy link, social button, and copyright line on shamiit.com footer.',
                            style: TextStyle(fontSize: 12.5, color: Colors.grey),
                          ),
                        ],
                      ),
                    ),
                    if (widget.canUpdate)
                      FilledButton.icon(
                        onPressed: _saving ? null : _saveFooterAndGlobal,
                        icon: const Icon(Icons.save_rounded, size: 17),
                        label: const Text('Save Footer & Global Settings'),
                      ),
                  ],
                ),
                const Divider(height: 24),
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    SizedBox(width: 320, child: TextField(controller: _legalNameCtrl, decoration: const InputDecoration(labelText: 'Company Legal Name'))),
                    SizedBox(width: 180, child: TextField(controller: _llpinCtrl, decoration: const InputDecoration(labelText: 'MCA LLPIN'))),
                    SizedBox(width: 300, child: TextField(controller: _llpinLabelCtrl, decoration: const InputDecoration(labelText: 'Footer LLPIN Line'))),
                    SizedBox(width: 240, child: TextField(controller: _emailCtrl, decoration: const InputDecoration(labelText: 'Official Email'))),
                    SizedBox(width: 200, child: TextField(controller: _phoneCtrl, decoration: const InputDecoration(labelText: 'Phone Display'))),
                    SizedBox(width: 340, child: TextField(controller: _locationCtrl, decoration: const InputDecoration(labelText: 'Office City & Country'))),
                    SizedBox(width: 360, child: TextField(controller: _whatsappCtrl, decoration: const InputDecoration(labelText: 'WhatsApp URL'))),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                    controller: _taglineCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(labelText: 'Footer Tagline')),
                const SizedBox(height: 10),
                TextField(
                    controller: _descCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(labelText: 'Footer Company Summary Paragraph')),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 12,
                  runSpacing: 10,
                  children: [
                    SizedBox(width: 220, child: TextField(controller: _quickTitleCtrl, decoration: const InputDecoration(labelText: 'Col 2 Heading'))),
                    SizedBox(width: 220, child: TextField(controller: _prodTitleCtrl, decoration: const InputDecoration(labelText: 'Col 3 Heading'))),
                    SizedBox(width: 220, child: TextField(controller: _connectTitleCtrl, decoration: const InputDecoration(labelText: 'Col 4 Heading'))),
                    SizedBox(width: 220, child: TextField(controller: _socialTitleCtrl, decoration: const InputDecoration(labelText: 'Col 5 Heading'))),
                  ],
                ),
                const SizedBox(height: 14),
                _linkCollectionEditor(
                  title: 'Footer Column 2: Quick Links',
                  subtitle: 'Navigation links shown across two clean sub-columns in the footer.',
                  list: _quickLinks,
                ),
                const SizedBox(height: 12),
                _linkCollectionEditor(
                  title: 'Footer Column 3: Platforms & Store Links',
                  subtitle: 'Keep commercial store links vs external sites like https://offcampuscareer.com clearly marked.',
                  list: _productLinks,
                ),
                const SizedBox(height: 12),
                _linkCollectionEditor(
                  title: 'Bottom Bar: Legal & Policy Links',
                  subtitle: 'Privacy Policy, App Privacy Policy, Terms & Conditions, Refund Policy, Disclaimer, etc.',
                  list: _legalLinks,
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surfaceContainerLowest,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                        color: Theme.of(context).dividerColor.withValues(alpha: 0.45)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text('Social Channels (${_socials.length})',
                                style: GoogleFonts.outfit(
                                    fontSize: 14.5, fontWeight: FontWeight.w800)),
                          ),
                          if (widget.canUpdate)
                            FilledButton.tonalIcon(
                              onPressed: () => _editSocialDialog(),
                              icon: const Icon(Icons.add_rounded, size: 16),
                              label: const Text('Add Social'),
                            ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: List.generate(_socials.length, (i) {
                          final s = _socials[i];
                          return InputChip(
                            label: Text('${s['name']} (${s['icon']})'),
                            onPressed: widget.canUpdate
                                ? () => _editSocialDialog(index: i)
                                : null,
                            onDeleted: widget.canUpdate
                                ? () => setState(() => _socials.removeAt(i))
                                : null,
                          );
                        }),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                    controller: _copyrightCtrl,
                    decoration: const InputDecoration(labelText: 'Footer Copyright Text')),
                const Divider(height: 28),
                Text('Default Global Conversion CTA Banner (Above Footer)',
                    style: GoogleFonts.outfit(
                        fontSize: 15.5, fontWeight: FontWeight.w800)),
                AppGradientSwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Display Conversion CTA Banner by Default'),
                  value: _showBanner,
                  onChanged: (v) => setState(() => _showBanner = v),
                ),
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    SizedBox(width: 260, child: TextField(controller: _banTitleCtrl, decoration: const InputDecoration(labelText: 'Banner Headline Prefix'))),
                    SizedBox(width: 240, child: TextField(controller: _banHlCtrl, decoration: const InputDecoration(labelText: 'Gradient Highlight'))),
                    SizedBox(width: 200, child: TextField(controller: _banBtnCtrl, decoration: const InputDecoration(labelText: 'Button Label'))),
                    SizedBox(width: 200, child: TextField(controller: _banRouteCtrl, decoration: const InputDecoration(labelText: 'Button Route'))),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(
                    controller: _banSubCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(labelText: 'Banner Subtitle')),
                if (widget.canUpdate) ...[
                  const SizedBox(height: 16),
                  Align(
                    alignment: Alignment.centerRight,
                    child: FilledButton.icon(
                      onPressed: _saving ? null : _saveFooterAndGlobal,
                      icon: const Icon(Icons.check_circle_outline_rounded,
                          size: 17),
                      label: const Text('Publish All Footer & Global Updates'),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}
