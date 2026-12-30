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
  int _studioSection = 0; // 0: Navigation & Header, 1: Footer & Links, 2: CTA Banner & Brand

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
          title: Text(existing == null ? 'Add Navigation Link' : 'Edit Navigation Link',
              style: GoogleFonts.outfit(fontWeight: FontWeight.w700)),
          content: SizedBox(
            width: 440,
            child: SingleChildScrollView(
              padding: const EdgeInsets.only(top: 12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                      controller: lblCtrl,
                      decoration: const InputDecoration(
                          labelText: 'Link Label *', border: OutlineInputBorder())),
                  const SizedBox(height: 12),
                  TextField(
                      controller: routeCtrl,
                      decoration: const InputDecoration(
                          labelText: 'Route or External URL *',
                          hintText: '/shop or https://offcampuscareer.com',
                          border: OutlineInputBorder())),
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
                child: const Text('Save Link')),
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
          title: Text(existing == null ? 'Add Social Channel' : 'Edit Social Channel',
              style: GoogleFonts.outfit(fontWeight: FontWeight.w700)),
          content: SizedBox(
            width: 440,
            child: SingleChildScrollView(
              padding: const EdgeInsets.only(top: 12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                      controller: nameCtrl,
                      decoration: const InputDecoration(
                          labelText: 'Platform Name *', border: OutlineInputBorder())),
                  const SizedBox(height: 12),
                  AppSearchableDropdownFormField<String>.fromMenuItems(
                    initialValue: iconsList.contains(icon)
                        ? icon
                        : (iconsList.isNotEmpty ? iconsList.first : 'globe'),
                    decoration: const InputDecoration(
                        labelText: 'Icon Key', border: OutlineInputBorder()),
                    items: iconsList
                        .map((e) => DropdownMenuItem(value: e, child: Text(e)))
                        .toList(),
                    onChanged: (v) => setD(() => icon = v ?? icon),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                      controller: hrefCtrl,
                      decoration: const InputDecoration(
                          labelText: 'Profile URL *', border: OutlineInputBorder())),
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
                child: const Text('Save Channel')),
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

  void _moveItem(List<Map<String, dynamic>> list, int index, int delta) {
    final next = index + delta;
    if (next < 0 || next >= list.length) return;
    setState(() {
      final item = list.removeAt(index);
      list.insert(next, item);
    });
  }

  Widget _responsiveFieldGrid(List<Widget> fields) {
    return LayoutBuilder(
      builder: (context, c) {
        final cols = c.maxWidth >= 980 ? 3 : (c.maxWidth >= 600 ? 2 : 1);
        final w = cols == 1 ? c.maxWidth : (c.maxWidth - (cols - 1) * 12) / cols;
        return Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [for (final f in fields) SizedBox(width: w, child: f)],
        );
      },
    );
  }

  Widget _linkGridCard({
    required String title,
    required String subtitle,
    required List<Map<String, dynamic>> list,
    bool allowExternal = true,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primary = Theme.of(context).colorScheme.primary;
    return PlatformSectionCard(
      title: '$title (${list.length})',
      subtitle: subtitle,
      trailing: [
        if (widget.canUpdate)
          FilledButton.tonalIcon(
            onPressed: () => _editLinkDialog(list, allowExternalToggle: allowExternal),
            icon: const Icon(Icons.add_rounded, size: 16),
            label: const Text('Add Link'),
          ),
      ],
      child: list.isEmpty
          ? const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Text('No links configured yet.',
                  style: TextStyle(fontSize: 12.5, color: Colors.grey)),
            )
          : Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: isDark ? const Color(0xFF1E293B) : const Color(0xFFE2E8F0),
                ),
              ),
              child: Column(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: isDark
                          ? const Color(0xFF1E293B).withValues(alpha: 0.45)
                          : const Color(0xFFF8FAFC),
                      borderRadius:
                          const BorderRadius.vertical(top: Radius.circular(10)),
                    ),
                    child: const Row(
                      children: [
                        SizedBox(
                            width: 34,
                            child: Text('#',
                                style: TextStyle(
                                    fontSize: 11, fontWeight: FontWeight.w700))),
                        Expanded(
                            flex: 2,
                            child: Text('Label',
                                style: TextStyle(
                                    fontSize: 11, fontWeight: FontWeight.w700))),
                        Expanded(
                            flex: 3,
                            child: Text('Route / URL',
                                style: TextStyle(
                                    fontSize: 11, fontWeight: FontWeight.w700))),
                        SizedBox(
                            width: 85,
                            child: Text('Target',
                                style: TextStyle(
                                    fontSize: 11, fontWeight: FontWeight.w700))),
                        SizedBox(
                            width: 112,
                            child: Text('Order & Actions',
                                textAlign: TextAlign.right,
                                style: TextStyle(
                                    fontSize: 11, fontWeight: FontWeight.w700))),
                      ],
                    ),
                  ),
                  for (var i = 0; i < list.length; i++)
                    Container(
                      padding:
                          const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(
                        border: Border(
                          top: BorderSide(
                            color: isDark
                                ? const Color(0xFF1E293B)
                                : const Color(0xFFE2E8F0),
                          ),
                        ),
                      ),
                      child: Row(
                        children: [
                          SizedBox(
                              width: 34,
                              child: Text('${i + 1}',
                                  style: GoogleFonts.jetBrainsMono(
                                      fontSize: 11.5, color: Colors.grey))),
                          Expanded(
                            flex: 2,
                            child: Text(
                              '${list[i]['label'] ?? ''}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  fontWeight: FontWeight.w700, fontSize: 12.5),
                            ),
                          ),
                          Expanded(
                            flex: 3,
                            child: Text(
                              '${list[i]['route'] ?? ''}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.jetBrainsMono(
                                  fontSize: 11.5, color: primary),
                            ),
                          ),
                          SizedBox(
                            width: 85,
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 7, vertical: 2),
                                decoration: BoxDecoration(
                                  color: (list[i]['external'] == true
                                          ? const Color(0xFF0EA5E9)
                                          : const Color(0xFF10B981))
                                      .withValues(alpha: 0.12),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  list[i]['external'] == true ? 'External ↗' : 'Internal',
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w700,
                                    color: list[i]['external'] == true
                                        ? const Color(0xFF0284C7)
                                        : const Color(0xFF059669),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          SizedBox(
                            width: 112,
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.end,
                              children: [
                                if (widget.canUpdate) ...[
                                  InkWell(
                                    onTap: i > 0 ? () => _moveItem(list, i, -1) : null,
                                    child: Padding(
                                      padding: const EdgeInsets.all(4),
                                      child: Icon(Icons.arrow_upward_rounded,
                                          size: 15,
                                          color: i > 0 ? null : Colors.grey.shade400),
                                    ),
                                  ),
                                  InkWell(
                                    onTap: i < list.length - 1
                                        ? () => _moveItem(list, i, 1)
                                        : null,
                                    child: Padding(
                                      padding: const EdgeInsets.all(4),
                                      child: Icon(Icons.arrow_downward_rounded,
                                          size: 15,
                                          color: i < list.length - 1
                                              ? null
                                              : Colors.grey.shade400),
                                    ),
                                  ),
                                  InkWell(
                                    onTap: () => _editLinkDialog(list,
                                        index: i, allowExternalToggle: allowExternal),
                                    child: const Padding(
                                      padding: EdgeInsets.all(4),
                                      child: Icon(Icons.edit_outlined, size: 15),
                                    ),
                                  ),
                                  InkWell(
                                    onTap: () => setState(() => list.removeAt(i)),
                                    child: const Padding(
                                      padding: EdgeInsets.all(4),
                                      child: Icon(Icons.delete_outline,
                                          size: 15, color: Colors.redAccent),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
    );
  }

  Widget _socialsGridCard() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primary = Theme.of(context).colorScheme.primary;
    return PlatformSectionCard(
      title: 'Social Channels (${_socials.length})',
      subtitle: 'Social profiles linked in the public footer Follow Us column.',
      trailing: [
        if (widget.canUpdate)
          FilledButton.tonalIcon(
            onPressed: () => _editSocialDialog(),
            icon: const Icon(Icons.add_rounded, size: 16),
            label: const Text('Add Social'),
          ),
      ],
      child: _socials.isEmpty
          ? const Text('No social channels configured.',
              style: TextStyle(fontSize: 12.5, color: Colors.grey))
          : Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: isDark ? const Color(0xFF1E293B) : const Color(0xFFE2E8F0),
                ),
              ),
              child: Column(
                children: [
                  for (var i = 0; i < _socials.length; i++)
                    Container(
                      padding:
                          const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                      decoration: BoxDecoration(
                        border: i == 0
                            ? null
                            : Border(
                                top: BorderSide(
                                  color: isDark
                                      ? const Color(0xFF1E293B)
                                      : const Color(0xFFE2E8F0),
                                ),
                              ),
                      ),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: primary.withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              '${_socials[i]['icon'] ?? 'globe'}'.toUpperCase(),
                              style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  color: primary),
                            ),
                          ),
                          const SizedBox(width: 10),
                          SizedBox(
                            width: 110,
                            child: Text('${_socials[i]['name'] ?? ''}',
                                style: const TextStyle(
                                    fontWeight: FontWeight.w700, fontSize: 12.5)),
                          ),
                          Expanded(
                            child: Text(
                              '${_socials[i]['href'] ?? ''}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.jetBrainsMono(
                                  fontSize: 11.5, color: Colors.grey),
                            ),
                          ),
                          if (widget.canUpdate) ...[
                            IconButton(
                              tooltip: 'Edit Channel',
                              icon: const Icon(Icons.edit_outlined, size: 16),
                              onPressed: () => _editSocialDialog(index: i),
                            ),
                            IconButton(
                              tooltip: 'Remove Channel',
                              icon: const Icon(Icons.delete_outline,
                                  size: 16, color: Colors.redAccent),
                              onPressed: () => setState(() => _socials.removeAt(i)),
                            ),
                          ],
                        ],
                      ),
                    ),
                ],
              ),
            ),
    );
  }

  Widget _liveHeaderPreviewStrip() {
    final navItems = [
      _navSolCtrl.text.trim(),
      if (_showStoreTab) _navStoreCtrl.text.trim(),
      _navProdCtrl.text.trim(),
      _navIndCtrl.text.trim(),
      _navPortCtrl.text.trim(),
      _navAboutCtrl.text.trim(),
      _navContactCtrl.text.trim(),
      ..._customNavLinks.map((e) => '${e['label'] ?? ''}'),
    ].where((s) => s.isNotEmpty).toList();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF0A0D1C), Color(0xFF171E42)],
        ),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFF334155)),
      ),
      child: Wrap(
        spacing: 16,
        runSpacing: 10,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    _brandCtrl.text.trim().isEmpty ? 'SHAMIIT' : _brandCtrl.text.trim(),
                    style: GoogleFonts.outfit(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                        fontSize: 15),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    decoration: BoxDecoration(
                      color: const Color(0xFF10B981).withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: const Text('LIVE NAVBAR PREVIEW',
                        style: TextStyle(
                            color: Color(0xFF34D399),
                            fontSize: 9.5,
                            fontWeight: FontWeight.w800)),
                  ),
                ],
              ),
              Text(
                _legalSubCtrl.text.trim(),
                style: const TextStyle(color: Colors.white60, fontSize: 10.5),
              ),
            ],
          ),
          Wrap(
            spacing: 10,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (final label in navItems)
                Text(label,
                    style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600)),
              if (_showCartIcon)
                const Icon(Icons.shopping_cart_outlined,
                    color: Colors.white70, size: 16),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(7),
                  border: Border.all(color: Colors.white24),
                ),
                child: Text(_portalLblCtrl.text.trim(),
                    style: const TextStyle(color: Colors.white, fontSize: 11)),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(7),
                  gradient: const LinearGradient(
                      colors: [Color(0xFF7C3AED), Color(0xFF2563EB)]),
                ),
                child: Text(_ctaLblCtrl.text.trim(),
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11,
                        fontWeight: FontWeight.w700)),
              ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(4, 4, 4, 24),
      children: [
        _liveHeaderPreviewStrip(),
        const SizedBox(height: 12),
        Wrap(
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
                  avatar: const Icon(Icons.web_asset_rounded, size: 16),
                  label: const Text('Header & Navigation'),
                  selected: _studioSection == 0,
                  onSelected: (_) => setState(() => _studioSection = 0),
                ),
                ChoiceChip(
                  avatar: const Icon(Icons.view_agenda_outlined, size: 16),
                  label: Text(
                      'Footer Columns & Links (${_quickLinks.length + _productLinks.length + _legalLinks.length})'),
                  selected: _studioSection == 1,
                  onSelected: (_) => setState(() => _studioSection = 1),
                ),
                ChoiceChip(
                  avatar: const Icon(Icons.campaign_outlined, size: 16),
                  label: const Text('Contact, Brand & Conversion Banner'),
                  selected: _studioSection == 2,
                  onSelected: (_) => setState(() => _studioSection = 2),
                ),
              ],
            ),
            Wrap(
              spacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: widget.onPreviewPublic,
                  icon: const Icon(Icons.open_in_new_rounded, size: 16),
                  label: const Text('Preview Live Site'),
                ),
                if (widget.canUpdate)
                  FilledButton.icon(
                    onPressed: _saving
                        ? null
                        : (_studioSection == 0 ? _saveHeader : _saveFooterAndGlobal),
                    icon: const Icon(Icons.save_rounded, size: 16),
                    label: Text(_studioSection == 0
                        ? 'Save Header & Nav'
                        : 'Save Footer & Global Settings'),
                  ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 14),
        if (_studioSection == 0) ...[
          PlatformSectionCard(
            title: 'Top Navbar Identity, Store Visibility & Actions',
            subtitle:
                'Control brand wording, primary CTA routes, Store tab toggle, and header dropdown tab labels.',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _responsiveFieldGrid([
                  TextField(
                      controller: _brandCtrl,
                      onChanged: (_) => setState(() {}),
                      decoration: const InputDecoration(labelText: 'Header Brand Name')),
                  TextField(
                      controller: _legalSubCtrl,
                      onChanged: (_) => setState(() {}),
                      decoration: const InputDecoration(labelText: 'Legal Entity Subtitle')),
                  TextField(
                      controller: _portalLblCtrl,
                      onChanged: (_) => setState(() {}),
                      decoration: const InputDecoration(labelText: 'Portal Button Label')),
                  TextField(
                      controller: _portalRouteCtrl,
                      decoration: const InputDecoration(labelText: 'Portal Route')),
                  TextField(
                      controller: _ctaLblCtrl,
                      onChanged: (_) => setState(() {}),
                      decoration: const InputDecoration(labelText: 'Primary CTA Label')),
                  TextField(
                      controller: _ctaRouteCtrl,
                      decoration: const InputDecoration(labelText: 'Primary CTA Route')),
                ]),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 24,
                  children: [
                    SizedBox(
                      width: 310,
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
                const Divider(height: 20),
                Text('Navigation Tab Labels',
                    style: GoogleFonts.outfit(
                        fontSize: 13.5, fontWeight: FontWeight.w700)),
                const SizedBox(height: 10),
                _responsiveFieldGrid([
                  TextField(controller: _navSolCtrl, onChanged: (_) => setState(() {}), decoration: const InputDecoration(labelText: 'Solutions Tab')),
                  TextField(controller: _navStoreCtrl, onChanged: (_) => setState(() {}), decoration: const InputDecoration(labelText: 'Store Tab')),
                  TextField(controller: _navProdCtrl, onChanged: (_) => setState(() {}), decoration: const InputDecoration(labelText: 'Products Tab')),
                  TextField(controller: _navIndCtrl, onChanged: (_) => setState(() {}), decoration: const InputDecoration(labelText: 'Industries Tab')),
                  TextField(controller: _navPortCtrl, onChanged: (_) => setState(() {}), decoration: const InputDecoration(labelText: 'Portfolio Tab')),
                  TextField(controller: _navAboutCtrl, onChanged: (_) => setState(() {}), decoration: const InputDecoration(labelText: 'About Tab')),
                  TextField(controller: _navContactCtrl, onChanged: (_) => setState(() {}), decoration: const InputDecoration(labelText: 'Contact Tab')),
                ]),
              ],
            ),
          ),
          const SizedBox(height: 14),
          _linkGridCard(
            title: 'Extra Custom Header Navigation Links',
            subtitle: 'Append additional internal or external items to the top navigation bar.',
            list: _customNavLinks,
          ),
        ] else if (_studioSection == 1) ...[
          PlatformSectionCard(
            title: 'Footer Column Headings',
            subtitle: 'Customize column titles across the 5-column public footer.',
            child: _responsiveFieldGrid([
              TextField(controller: _quickTitleCtrl, decoration: const InputDecoration(labelText: 'Col 2 Heading (Quick Links)')),
              TextField(controller: _prodTitleCtrl, decoration: const InputDecoration(labelText: 'Col 3 Heading (Platforms & Store)')),
              TextField(controller: _connectTitleCtrl, decoration: const InputDecoration(labelText: 'Col 4 Heading (Connect)')),
              TextField(controller: _socialTitleCtrl, decoration: const InputDecoration(labelText: 'Col 5 Heading (Follow Us)')),
            ]),
          ),
          const SizedBox(height: 14),
          _linkGridCard(
            title: 'Footer Column 2: Quick Links',
            subtitle: 'Navigation links shown across two clean sub-columns in the footer.',
            list: _quickLinks,
          ),
          const SizedBox(height: 14),
          _linkGridCard(
            title: 'Footer Column 3: Platforms & Store Links',
            subtitle: 'Keep commercial store links vs external sites like https://offcampuscareer.com clearly marked.',
            list: _productLinks,
          ),
          const SizedBox(height: 14),
          _linkGridCard(
            title: 'Bottom Bar: Legal & Policy Links',
            subtitle: 'Privacy Policy, App Privacy Policy, Terms & Conditions, Refund Policy, Disclaimer, etc.',
            list: _legalLinks,
          ),
        ] else ...[
          PlatformSectionCard(
            title: 'Corporate Contact Info, Legal Identity & Social Channels',
            subtitle: 'Single source of truth synced across website footer, Track Status, onboarding support & JSON-LD.',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _responsiveFieldGrid([
                  TextField(controller: _legalNameCtrl, decoration: const InputDecoration(labelText: 'Company Legal Name')),
                  TextField(controller: _llpinCtrl, decoration: const InputDecoration(labelText: 'MCA LLPIN')),
                  TextField(controller: _llpinLabelCtrl, decoration: const InputDecoration(labelText: 'Footer LLPIN Line')),
                  TextField(controller: _emailCtrl, decoration: const InputDecoration(labelText: 'Official Support Email')),
                  TextField(controller: _phoneCtrl, decoration: const InputDecoration(labelText: 'Official Support Phone')),
                  TextField(controller: _locationCtrl, decoration: const InputDecoration(labelText: 'Office City & Country')),
                  TextField(controller: _whatsappCtrl, decoration: const InputDecoration(labelText: 'WhatsApp URL')),
                  TextField(controller: _copyrightCtrl, decoration: const InputDecoration(labelText: 'Footer Copyright Text')),
                ]),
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
              ],
            ),
          ),
          const SizedBox(height: 14),
          _socialsGridCard(),
          const SizedBox(height: 14),
          PlatformSectionCard(
            title: 'Default Global Conversion CTA Banner (Above Footer)',
            subtitle: 'Customize the primary conversion section displayed before the footer across pages.',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AppGradientSwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Display Conversion CTA Banner by Default'),
                  value: _showBanner,
                  onChanged: (v) => setState(() => _showBanner = v),
                ),
                const SizedBox(height: 8),
                _responsiveFieldGrid([
                  TextField(controller: _banTitleCtrl, decoration: const InputDecoration(labelText: 'Banner Headline Prefix')),
                  TextField(controller: _banHlCtrl, decoration: const InputDecoration(labelText: 'Gradient Highlight')),
                  TextField(controller: _banBtnCtrl, decoration: const InputDecoration(labelText: 'Button Label')),
                  TextField(controller: _banRouteCtrl, decoration: const InputDecoration(labelText: 'Button Route')),
                ]),
                const SizedBox(height: 10),
                TextField(
                    controller: _banSubCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(labelText: 'Banner Subtitle')),
              ],
            ),
          ),
        ],
      ],
    );
  }
}
