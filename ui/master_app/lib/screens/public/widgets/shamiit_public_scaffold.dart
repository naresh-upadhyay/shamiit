import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shamiit_core/shamiit_core.dart';
import 'package:url_launcher/url_launcher.dart';

import '../public_website_provider.dart';
import 'shamiit_design_tokens.dart';

/// Shared responsive scaffold for all 10+ SHAMIIT multi-page public routes.
/// Renders the unified midnight-navy header with active violet pill, dropdowns,
/// mobile drawer, conversion banner, 5-column dark footer, and live AI Concierge.
class ShamiitPublicScaffold extends ConsumerStatefulWidget {
  /// Active nav key: 'home', 'solutions', 'products', 'industries',
  /// 'portfolio', 'about', 'careers', 'contact', 'start-project'
  final String activeNav;
  final Widget child;
  final bool showCtaBanner;
  final String bannerTitle;
  final String bannerHighlight;
  final String bannerSub;
  final String bannerButtonLabel;
  final String bannerButtonRoute;

  const ShamiitPublicScaffold({
    super.key,
    required this.activeNav,
    required this.child,
    this.showCtaBanner = true,
    this.bannerTitle = 'Have a bold idea? ',
    this.bannerHighlight = 'Let’s engineer it.',
    this.bannerSub =
        'From concept to scalable product, we turn your vision into real, high-impact digital solutions.',
    this.bannerButtonLabel = 'Start a Project',
    this.bannerButtonRoute = '/start-a-project',
  });

  @override
  ConsumerState<ShamiitPublicScaffold> createState() =>
      _ShamiitPublicScaffoldState();
}

class _ShamiitPublicScaffoldState extends ConsumerState<ShamiitPublicScaffold> {
  final _scrollCtrl = ScrollController();

  // Floating AI Concierge state (preserved live FastAPI integration)
  bool _chatOpen = false;
  bool _showContactForm = false;
  bool _chatSending = false;
  String? _convId;
  String? _sessionToken;
  String _handoverStatus = 'AI_ACTIVE';
  String? _assignedAgentName;
  Timer? _chatPollTimer;
  final List<Map<String, String>> _chatMsgs = [
    {
      'role': 'ai',
      'sender_name': 'Shami AI Concierge',
      'text':
          'Welcome to Shami Innovation & Technologies LLP (SHAMIIT, LLPIN: ABZ-3395)! Ask about software engineering, AI automation, EduSHAMIIT B2B Partner licensing, or our products.'
    }
  ];
  final _chatCtrl = TextEditingController();
  final _chatNameCtrl = TextEditingController();
  final _chatEmailCtrl = TextEditingController();
  final _chatPhoneCtrl = TextEditingController();
  final _chatScrollCtrl = ScrollController();

  @override
  void dispose() {
    _chatPollTimer?.cancel();
    _scrollCtrl.dispose();
    _chatCtrl.dispose();
    _chatNameCtrl.dispose();
    _chatEmailCtrl.dispose();
    _chatPhoneCtrl.dispose();
    _chatScrollCtrl.dispose();
    super.dispose();
  }

  void _go(String route) {
    if (_scrollCtrl.hasClients) _scrollCtrl.jumpTo(0);
    context.go(route);
  }

  Future<void> _openExternal(String url) async {
    final uri = Uri.tryParse(url);
    if (uri != null) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  void _startChatPolling() {
    _chatPollTimer?.cancel();
    if (_convId == null || !_chatOpen) return;
    _chatPollTimer =
        Timer.periodic(const Duration(seconds: 3), (_) => _pollChatMessages());
  }

  void _syncChatStateFromBundle(Map<String, dynamic> data) {
    final rawMsgs = data['messages'] as List<dynamic>? ?? [];
    final serverMsgs = <Map<String, String>>[];
    for (final m in rawMsgs) {
      if (m is! Map) continue;
      final role = (m['sender_type'] ?? 'ai').toString().toLowerCase();
      final sname = (m['sender_name'] ??
              (role == 'agent'
                  ? 'SHAMIIT Engineer'
                  : (role == 'visitor' ? 'You' : 'Shami AI Concierge')))
          .toString();
      final body = (m['content'] ?? m['body_text'] ?? '').toString();
      if (body.trim().isEmpty) continue;
      serverMsgs.add({'role': role, 'sender_name': sname, 'text': body});
    }
    if (!mounted) return;
    setState(() {
      if (data['conversation_id'] != null) _convId = data['conversation_id'].toString();
      if (data['session_token'] != null) _sessionToken = data['session_token'].toString();
      if (data['handover_status'] != null) {
        _handoverStatus = data['handover_status'].toString().toUpperCase();
      }
      _assignedAgentName = data['assigned_agent_name']?.toString();
      if (serverMsgs.isNotEmpty) {
        _chatMsgs
          ..clear()
          ..addAll(serverMsgs);
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_chatScrollCtrl.hasClients) {
        _chatScrollCtrl.jumpTo(_chatScrollCtrl.position.maxScrollExtent);
      }
    });
  }

  Future<void> _pollChatMessages() async {
    final cid = _convId;
    if (cid == null || !_chatOpen || !mounted) return;
    try {
      final tok = _sessionToken != null
          ? '?session_token=${Uri.encodeQueryComponent(_sessionToken!)}'
          : '';
      final res =
          await MasterApiService().get('/api/public/live-chat/$cid/messages$tok');
      final data = res['data'] as Map<String, dynamic>?;
      if (data != null && mounted) _syncChatStateFromBundle(data);
    } catch (_) {}
  }

  Future<void> _requestHumanAgent() async {
    try {
      if (_convId == null) {
        await _sendChat(
            requestHandover: true,
            overrideMessage: 'Please connect me with a live SHAMIIT engineer.');
        return;
      }
      final res = await MasterApiService()
          .post('/api/public/live-chat/$_convId/handover', {});
      final data = res['data'] as Map<String, dynamic>?;
      if (data != null && mounted) {
        _syncChatStateFromBundle(data);
        _startChatPolling();
      }
    } catch (e) {
      if (mounted) showMasterToast(context, e.toString(), isError: true);
    }
  }

  Future<void> _sendChat(
      {bool requestHandover = false, String? overrideMessage}) async {
    final text = (overrideMessage ?? _chatCtrl.text).trim();
    if (text.isEmpty || _chatSending) return;
    if (overrideMessage == null) _chatCtrl.clear();
    final vName =
        _chatNameCtrl.text.trim().isNotEmpty ? _chatNameCtrl.text.trim() : 'Website Visitor';
    setState(() {
      _chatSending = true;
      _chatMsgs.add({'role': 'visitor', 'sender_name': vName, 'text': text});
    });
    try {
      final res = await MasterApiService().post('/api/public/live-chat', {
        if (_convId != null) 'conversation_id': _convId,
        if (_sessionToken != null) 'session_token': _sessionToken,
        'visitor_name': vName,
        'visitor_email': _chatEmailCtrl.text.trim(),
        'visitor_phone': _chatPhoneCtrl.text.trim(),
        'request_handover': requestHandover,
        'message': text,
      });
      if (!mounted) return;
      final data = res['data'] as Map<String, dynamic>? ?? {};
      _syncChatStateFromBundle(data);
      _startChatPolling();
    } catch (_) {
      if (mounted) {
        setState(() => _chatMsgs.add({
              'role': 'ai',
              'sender_name': 'Shami AI Concierge',
              'text': 'Reach our team directly at info@shamiit.com or +91 95484 50539.'
            }));
      }
    } finally {
      if (mounted) setState(() => _chatSending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final siteData = ref.watch(publicWebsiteProvider);
    final cart = ref.watch(cartProvider);
    final g = siteData.globalSettings;
    final legalName = '${g['legal_name'] ?? 'Shami Innovation and Technologies LLP'}';
    final tagline = '${g['tagline'] ?? 'Imagine Beyond Imagination.\nEngineer Beyond Expectations.'}';
    final location = '${g['location_full'] ?? 'Greater Noida, Uttar Pradesh, India'}';
    final llpin = '${g['llpin'] ?? 'ABZ-3395'}';
    final email = '${g['email'] ?? 'info@shamiit.com'}';
    final phone = '${g['phone_display'] ?? '+91 95484 50539'}';

    final width = MediaQuery.sizeOf(context).width;
    final isWide = width >= 1060;
    final isTablet = width >= 660;

    return Scaffold(
      backgroundColor: Colors.white,
      endDrawer: !isWide ? _buildMobileDrawer(legalName) : null,
      appBar: PreferredSize(
        preferredSize: const Size.fromHeight(72),
        child: Container(
          decoration: BoxDecoration(
            color: ShamiitPalette.navy.withValues(alpha: 0.97),
            border: Border(
              bottom: BorderSide(color: Colors.white.withValues(alpha: 0.09)),
            ),
          ),
          child: SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1320),
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: isWide ? 36 : 14),
                  child: Row(
                    children: [
                      ShamiitRouteLink(
                        route: '/',
                        onTapOverride: () => _go('/'),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const ShamiitBrandMark(size: 36),
                            const SizedBox(width: 10),
                            ConstrainedBox(
                              constraints: BoxConstraints(
                                  maxWidth: isWide ? 220 : (isTablet ? 190 : 120)),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Flexible(
                                        child: Text(
                                          'SHAMIIT',
                                          overflow: TextOverflow.ellipsis,
                                          style: ShamiitPalette.sans(
                                            fontSize: isWide ? 19 : 17,
                                            fontWeight: FontWeight.w800,
                                            color: Colors.white,
                                            height: 1.05,
                                          ),
                                        ),
                                      ),
                                      Text('®',
                                          style: ShamiitPalette.sans(
                                              fontSize: 10,
                                              color: Colors.white70,
                                              height: 1)),
                                    ],
                                  ),
                                  if (isTablet)
                                    Text(
                                      legalName,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: ShamiitPalette.sans(
                                        fontSize: 9.8,
                                        color:
                                            Colors.white.withValues(alpha: 0.72),
                                        height: 1.2,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (isWide) ...[
                        const SizedBox(width: 18),
                        Container(
                          width: 1,
                          height: 26,
                          color: Colors.white.withValues(alpha: 0.16),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              children: [
                                _NavDropdownItem(
                                  label: 'Solutions',
                                  active: widget.activeNav == 'solutions',
                                  onTap: () => _go('/solutions'),
                                  items: const [
                                    ('Solutions Overview', '/solutions'),
                                    ('All 32+ Services Catalogue', '/service'),
                                    (
                                      'Custom Software Development',
                                      '/software-development'
                                    ),
                                    (
                                      'Game & Interactive Dev',
                                      '/game-development'
                                    ),
                                  ],
                                  onSelect: _go,
                                ),
                                _NavDropdownItem(
                                  label: 'Products',
                                  active: widget.activeNav == 'products',
                                  onTap: () => _go('/products'),
                                  items: const [
                                    ('All Products Ecosystem', '/products'),
                                    ('Software License Store', '/shop'),
                                    ('Apna School', '/apna-school'),
                                    ('Meri Gym', '/meri-gym'),
                                    ('Apni Coaching', '/apni-coaching'),
                                    ('EduSHAMIIT ERP', '/school-erp'),
                                    ('Kisan Mitra', '/kisan-mitra'),
                                    ('Offcampuscareer', '/offcampuscareer'),
                                    ('Parth AI (R&D)', '/parth-ai'),
                                    ('Desktop Games', '/desktop-games'),
                                  ],
                                  onSelect: _go,
                                ),
                                _NavButton(
                                  label: 'Industries',
                                  route: '/industries',
                                  active: widget.activeNav == 'industries',
                                  onTap: () => _go('/industries'),
                                ),
                                _NavButton(
                                  label: 'Portfolio',
                                  route: '/portfolio',
                                  active: widget.activeNav == 'portfolio',
                                  onTap: () => _go('/portfolio'),
                                ),
                                _NavDropdownItem(
                                  label: 'About',
                                  active: widget.activeNav == 'about' ||
                                      widget.activeNav == 'careers' ||
                                      widget.activeNav == 'insights',
                                  onTap: () => _go('/about'),
                                  items: const [
                                    ('About SHAMIIT', '/about'),
                                    ('Insights & Research Blog', '/blog'),
                                    ('Client Testimonials', '/testimonial'),
                                    ('Frequently Asked Questions', '/faq'),
                                    ('Careers (Open Positions)', '/careers'),
                                  ],
                                  onSelect: _go,
                                ),
                                _NavButton(
                                  label: 'Contact',
                                  route: '/contact',
                                  active: widget.activeNav == 'contact',
                                  onTap: () => _go('/contact'),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        ShamiitRouteLink(
                          route: '/cart',
                          onTapOverride: () => _go('/cart'),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 7),
                            decoration: BoxDecoration(
                              color: cart.totalCount > 0
                                  ? ShamiitPalette.violet.withValues(alpha: 0.25)
                                  : Colors.white.withValues(alpha: 0.06),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                  color: cart.totalCount > 0
                                      ? ShamiitPalette.cyan.withValues(alpha: 0.5)
                                      : Colors.white.withValues(alpha: 0.14)),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.shopping_cart_outlined,
                                    size: 16,
                                    color: cart.totalCount > 0
                                        ? ShamiitPalette.cyan
                                        : Colors.white70),
                                if (cart.totalCount > 0) ...[
                                  const SizedBox(width: 5),
                                  Text(
                                    '${cart.totalCount}',
                                    style: ShamiitPalette.sans(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w800,
                                        color: Colors.white),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        ShamiitRouteLink(
                          route: '/login',
                          onTapOverride: () => _go('/login'),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 6),
                            child: Text(
                              'Portal',
                              style: ShamiitPalette.sans(
                                  fontSize: 12.8,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.white70),
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        ShamiitGradientButton(
                          label: 'Start a Project',
                          route: '/start-a-project',
                          icon: Icons.arrow_forward_rounded,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 18, vertical: 10),
                          fontSize: 13,
                          borderRadius: 11,
                          onPressed: () => _go('/start-a-project'),
                        ),
                      ] else ...[
                        const Spacer(),
                        if (width >= 480) ...[
                          ShamiitRouteLink(
                            route: '/cart',
                            onTapOverride: () => _go('/cart'),
                            child: Stack(
                              clipBehavior: Clip.none,
                              children: [
                                const Padding(
                                  padding: EdgeInsets.all(5),
                                  child: Icon(Icons.shopping_cart_outlined,
                                      color: Colors.white, size: 20),
                                ),
                                if (cart.totalCount > 0)
                                  Positioned(
                                    right: 0,
                                    top: 0,
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 5, vertical: 1),
                                      decoration: BoxDecoration(
                                        color: ShamiitPalette.violet,
                                        borderRadius: BorderRadius.circular(99),
                                      ),
                                      child: Text('${cart.totalCount}',
                                          style: const TextStyle(
                                              color: Colors.white,
                                              fontSize: 10,
                                              fontWeight: FontWeight.w800)),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 6),
                        ],
                        ShamiitGradientButton(
                          label: isTablet ? 'Start a Project' : 'Project',
                          route: '/start-a-project',
                          icon: Icons.arrow_forward_rounded,
                          padding: EdgeInsets.symmetric(
                              horizontal: isTablet ? 13 : 11, vertical: 9),
                          fontSize: isTablet ? 12.2 : 11.8,
                          borderRadius: 10,
                          onPressed: () => _go('/start-a-project'),
                        ),
                        const SizedBox(width: 4),
                        Builder(
                          builder: (ctx) => IconButton(
                            tooltip: 'Open Menu',
                            onPressed: () => Scaffold.of(ctx).openEndDrawer(),
                            icon: const Icon(Icons.menu_rounded,
                                color: Colors.white, size: 24),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
      body: Stack(
        children: [
          SelectionArea(
            child: SingleChildScrollView(
              controller: _scrollCtrl,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  widget.child,
                  if (widget.showCtaBanner) _buildCtaBanner(isWide),
                  _buildFooter(
                    isWide: isWide,
                    legalName: legalName,
                    tagline: tagline,
                    location: location,
                    llpin: llpin,
                    email: email,
                    phone: phone,
                  ),
                ],
              ),
            ),
          ),
          // Floating AI Concierge
          Positioned(
            right: 20,
            bottom: 20,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                if (_chatOpen) _buildChatPanel(width),
                MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: GestureDetector(
                    onTap: () {
                      setState(() => _chatOpen = !_chatOpen);
                      if (_chatOpen && _convId != null) {
                        _pollChatMessages();
                        _startChatPolling();
                      } else {
                        _chatPollTimer?.cancel();
                      }
                    },
                    child: Container(
                      padding: EdgeInsets.symmetric(
                          horizontal: isTablet ? 18 : 14,
                          vertical: isTablet ? 12 : 10),
                      decoration: BoxDecoration(
                        gradient: ShamiitPalette.ctaGradient,
                        borderRadius: BorderRadius.circular(999),
                        boxShadow: [
                          BoxShadow(
                              color: ShamiitPalette.violet.withValues(alpha: 0.45),
                              blurRadius: 24,
                              offset: const Offset(0, 8)),
                        ],
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                              _chatOpen
                                  ? Icons.close_rounded
                                  : Icons.chat_bubble_outline_rounded,
                              color: Colors.white,
                              size: 18),
                          const SizedBox(width: 8),
                          Text(
                            _chatOpen
                                ? 'Close'
                                : (isTablet ? 'Ask SHAMIIT' : 'Ask AI'),
                            style: ShamiitPalette.sans(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: Colors.white),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMobileDrawer(String legalName) {
    final items = const [
      ('Home', '/', Icons.home_outlined),
      ('Solutions', '/solutions', Icons.auto_awesome_mosaic_outlined),
      ('All Services (32+)', '/service', Icons.design_services_outlined),
      ('Products', '/products', Icons.view_in_ar_outlined),
      ('Software Store', '/shop', Icons.storefront_outlined),
      ('Shopping Cart', '/cart', Icons.shopping_cart_outlined),
      ('Industries', '/industries', Icons.apartment_outlined),
      ('Portfolio', '/portfolio', Icons.work_outline_rounded),
      ('Insights & Blog', '/blog', Icons.article_outlined),
      ('Testimonials', '/testimonial', Icons.format_quote_rounded),
      ('FAQ', '/faq', Icons.help_outline_rounded),
      ('About Us', '/about', Icons.info_outline_rounded),
      ('Careers', '/careers', Icons.badge_outlined),
      ('Contact', '/contact', Icons.mail_outline_rounded),
      ('Book a Meeting', '/book-a-meeting', Icons.calendar_month_outlined),
      ('Start a Project', '/start-a-project', Icons.rocket_launch_outlined),
      ('Partner Portal Login', '/login', Icons.lock_open_rounded),
    ];
    return Drawer(
      backgroundColor: ShamiitPalette.navy,
      child: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Row(
              children: [
                const ShamiitBrandMark(size: 32),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('SHAMIIT®',
                          style: ShamiitPalette.sans(
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                              color: Colors.white)),
                      Text(legalName,
                          style: ShamiitPalette.sans(
                              fontSize: 10, color: Colors.white60)),
                    ],
                  ),
                ),
              ],
            ),
            const Divider(height: 28, color: Colors.white12),
            ...items.map((it) => ShamiitRouteLink(
                  route: it.$2,
                  onTapOverride: () {
                    Navigator.pop(context);
                    _go(it.$2);
                  },
                  child: ListTile(
                    leading: Icon(it.$3, color: ShamiitPalette.cyan, size: 20),
                    title: Text(it.$1,
                        style: ShamiitPalette.sans(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: Colors.white)),
                  ),
                )),
          ],
        ),
      ),
    );
  }

  Widget _buildCtaBanner(bool isWide) {
    return Container(
      color: Colors.white,
      padding: EdgeInsets.symmetric(
          horizontal: isWide ? 40 : 18, vertical: isWide ? 36 : 24),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1320),
          child: Container(
            padding: EdgeInsets.symmetric(
                horizontal: isWide ? 40 : 22, vertical: isWide ? 32 : 24),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              gradient: const LinearGradient(
                colors: [
                  Color(0xFF140D34),
                  Color(0xFF221354),
                  Color(0xFF0D2148)
                ],
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
              ),
              boxShadow: [
                BoxShadow(
                    color: ShamiitPalette.violet.withValues(alpha: 0.25),
                    blurRadius: 34,
                    offset: const Offset(0, 14)),
              ],
            ),
            child: LayoutBuilder(
              builder: (context, c) {
                final row = c.maxWidth >= 820;
                final title = Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(widget.bannerTitle,
                        style: ShamiitPalette.serif(
                            fontSize: isWide ? 30 : 23, color: Colors.white)),
                    GradientText(widget.bannerHighlight,
                        gradient: ShamiitPalette.textLightGradient,
                        style: ShamiitPalette.serif(
                            fontSize: isWide ? 30 : 23,
                            fontStyle: FontStyle.italic)),
                  ],
                );
                final sub = Text(widget.bannerSub,
                    style: ShamiitPalette.sans(
                        fontSize: 13.5,
                        color: Colors.white.withValues(alpha: 0.85),
                        height: 1.5));
                final btn = ElevatedButton.icon(
                  onPressed: () => _go(widget.bannerButtonRoute),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: ShamiitPalette.ink,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 22, vertical: 14),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12)),
                  ),
                  icon: const Icon(Icons.arrow_forward_rounded, size: 17),
                  label: Text(widget.bannerButtonLabel,
                      style: ShamiitPalette.sans(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: ShamiitPalette.ink)),
                );
                if (row) {
                  return Row(
                    children: [
                      Expanded(flex: 5, child: title),
                      Container(
                          width: 1,
                          height: 48,
                          margin: const EdgeInsets.symmetric(horizontal: 22),
                          color: Colors.white24),
                      Expanded(flex: 4, child: sub),
                      const SizedBox(width: 22),
                      btn,
                    ],
                  );
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    title,
                    const SizedBox(height: 10),
                    sub,
                    const SizedBox(height: 16),
                    btn,
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildFooter({
    required bool isWide,
    required String legalName,
    required String tagline,
    required String location,
    required String llpin,
    required String email,
    required String phone,
  }) {
    Widget qLink(String label, String route, String navKey) {
      final isAct = widget.activeNav == navKey;
      return ShamiitRouteLink(
        route: route,
        onTapOverride: () => _go(route),
        child: Container(
          padding: isAct
              ? const EdgeInsets.symmetric(horizontal: 10, vertical: 3)
              : const EdgeInsets.symmetric(vertical: 2),
          decoration: isAct
              ? BoxDecoration(
                  gradient: ShamiitPalette.ctaGradient,
                  borderRadius: BorderRadius.circular(7),
                )
              : null,
          child: Text(
            label,
            style: ShamiitPalette.sans(
              fontSize: 12.6,
              fontWeight: isAct ? FontWeight.w700 : FontWeight.w500,
              color: isAct ? Colors.white : Colors.white70,
            ),
          ),
        ),
      );
    }

    return Container(
      color: const Color(0xFF070B1E),
      padding: EdgeInsets.fromLTRB(
          isWide ? 40 : 18, 48, isWide ? 40 : 18, 86),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1320),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              LayoutBuilder(
                builder: (context, c) {
                  final wide = c.maxWidth >= 900;
                  final brandCol = Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const ShamiitBrandMark(size: 34),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('SHAMIIT®',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: ShamiitPalette.sans(
                                        fontSize: 18,
                                        fontWeight: FontWeight.w800,
                                        color: Colors.white,
                                        height: 1.1)),
                                Text(legalName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: ShamiitPalette.sans(
                                        fontSize: 9.5,
                                        color: Colors.white60,
                                        height: 1.2)),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Text(
                        tagline,
                        style: ShamiitPalette.sans(
                            fontSize: 12.3,
                            color: Colors.white70,
                            height: 1.5),
                      ),
                    ],
                  );
                  final quickCol = Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Quick Links',
                          style: ShamiitPalette.sans(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: Colors.white)),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 22,
                        runSpacing: 8,
                        children: [
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              qLink('Solutions', '/solutions', 'solutions'),
                              const SizedBox(height: 6),
                              qLink('All 32+ Services', '/service', 'service'),
                              const SizedBox(height: 6),
                              qLink('Products', '/products', 'products'),
                              const SizedBox(height: 6),
                              qLink('Software Store', '/shop', 'shop'),
                              const SizedBox(height: 6),
                              qLink('Industries', '/industries', 'industries'),
                              const SizedBox(height: 6),
                              qLink('Portfolio', '/portfolio', 'portfolio'),
                            ],
                          ),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              qLink('Insights & Blogs', '/blog', 'insights'),
                              const SizedBox(height: 6),
                              qLink('FAQ', '/faq', 'faq'),
                              const SizedBox(height: 6),
                              qLink('Testimonials', '/testimonial', 'testimonial'),
                              const SizedBox(height: 6),
                              qLink('About Us', '/about', 'about'),
                              const SizedBox(height: 6),
                              qLink('Careers', '/careers', 'careers'),
                              const SizedBox(height: 6),
                              qLink('Contact & Booking', '/contact', 'contact'),
                            ],
                          ),
                        ],
                      ),
                    ],
                  );
                  final prodCol = Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Our Products',
                          style: ShamiitPalette.sans(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: Colors.white)),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 12,
                        runSpacing: 6,
                        children: [
                          _FLink('Apna School', '/apna-school', () => _go('/apna-school')),
                          _FLink('Meri Gym', '/meri-gym', () => _go('/meri-gym')),
                          _FLink('Apni Coaching', '/apni-coaching', () => _go('/apni-coaching')),
                          _FLink('EduSHAMIIT ERP', '/school-erp', () => _go('/school-erp')),
                          _FLink('Kisan Mitra', '/kisan-mitra', () => _go('/kisan-mitra')),
                          _FLink('Offcampuscareer', '/offcampuscareer', () => _go('/offcampuscareer')),
                          _FLink('Software Store', '/shop', () => _go('/shop')),
                          _FLink('Parth AI (R&D)', '/parth-ai', () => _go('/parth-ai'), dim: true),
                          _FLink('SHAMIIT Games', '/desktop-games', () => _go('/desktop-games'), dim: true),
                        ],
                      ),
                    ],
                  );
                  final metaCol = Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Contact & Legal',
                          style: ShamiitPalette.sans(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: Colors.white)),
                      const SizedBox(height: 10),
                      _FMeta(Icons.location_on_outlined, location),
                      const SizedBox(height: 7),
                      _FMeta(Icons.account_balance_outlined,
                          'MCA Registered LLP • LLPIN: $llpin'),
                      const SizedBox(height: 7),
                      _FMeta(Icons.email_outlined, email),
                      const SizedBox(height: 7),
                      _FMeta(Icons.phone_outlined, phone),
                    ],
                  );
                  final socialCol = Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Follow Us',
                          style: ShamiitPalette.sans(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: Colors.white)),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          _FSocial(Icons.work_outline_rounded, 'LinkedIn',
                              () => _openExternal('https://www.linkedin.com/company/shamiit')),
                          _FSocial(Icons.play_circle_outline_rounded, 'YouTube',
                              () => _openExternal('https://www.youtube.com/@shamiitltd')),
                          _FSocial(Icons.public_rounded, 'Facebook',
                              () => _openExternal('https://www.facebook.com/shamiit')),
                          _FSocial(Icons.chat_bubble_outline_rounded, 'WhatsApp',
                              () => _openExternal('https://wa.me/919548450539')),
                        ],
                      ),
                    ],
                  );

                  if (wide) {
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(flex: 3, child: brandCol),
                        const SizedBox(width: 22),
                        Expanded(flex: 3, child: quickCol),
                        const SizedBox(width: 22),
                        Expanded(flex: 3, child: prodCol),
                        const SizedBox(width: 22),
                        Expanded(flex: 3, child: metaCol),
                        const SizedBox(width: 22),
                        Expanded(flex: 2, child: socialCol),
                      ],
                    );
                  }
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      brandCol,
                      const SizedBox(height: 22),
                      quickCol,
                      const SizedBox(height: 22),
                      prodCol,
                      const SizedBox(height: 22),
                      metaCol,
                      const SizedBox(height: 22),
                      socialCol,
                    ],
                  );
                },
              ),
              const Divider(height: 40, color: Colors.white12),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                runSpacing: 10,
                children: [
                  Text(
                    '© 2026 $legalName (SHAMIIT). All rights reserved.',
                    style: ShamiitPalette.sans(fontSize: 12, color: Colors.white54),
                  ),
                  Wrap(
                    spacing: 14,
                    runSpacing: 8,
                    children: [
                      _FLink('Privacy Policy', '/privacy-policy', () => _go('/privacy-policy'), dim: true),
                      _FLink('App Privacy Policy', '/app-privacy-policy', () => _go('/app-privacy-policy'), dim: true),
                      _FLink('Terms & Conditions', '/terms-of-service', () => _go('/terms-of-service'), dim: true),
                      _FLink('Refund Policy', '/refund-policy', () => _go('/refund-policy'), dim: true),
                      _FLink('Disclaimer', '/disclaimer', () => _go('/disclaimer'), dim: true),
                      _FLink('Blogs', '/blog', () => _go('/blog'), dim: true),
                      _FLink('FAQ', '/faq', () => _go('/faq'), dim: true),
                      _FLink('Cart', '/cart', () => _go('/cart'), dim: true),
                      _FLink('Partner Login', '/login', () => _go('/login'), dim: true),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildChatPanel(double width) {
    return Container(
      width: width < 420 ? width - 32 : 390,
      height: 460,
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: ShamiitPalette.violet.withValues(alpha: 0.35)),
        boxShadow: [
          BoxShadow(
              color: ShamiitPalette.navy.withValues(alpha: 0.25), blurRadius: 32)
        ],
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                  colors: [ShamiitPalette.navy, Color(0xFF1F144A)]),
              borderRadius: BorderRadius.vertical(top: Radius.circular(17)),
            ),
            child: Row(
              children: [
                Icon(
                    _handoverStatus == 'AGENT_JOINED'
                        ? Icons.support_agent_rounded
                        : Icons.smart_toy_rounded,
                    color: ShamiitPalette.cyan,
                    size: 19),
                const SizedBox(width: 9),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _handoverStatus == 'AGENT_JOINED'
                            ? '${_assignedAgentName ?? 'SHAMIIT Engineer'} (Live)'
                            : (_handoverStatus == 'QUEUED'
                                ? 'Connecting to Engineer...'
                                : 'Shami AI & Live Concierge'),
                        style: ShamiitPalette.sans(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                            fontSize: 13),
                      ),
                      Text(
                        _handoverStatus == 'AGENT_JOINED'
                            ? 'Human agent active • AI paused'
                            : 'Ask AI or request human help',
                        style: ShamiitPalette.sans(
                            color: ShamiitPalette.cyan, fontSize: 10.5),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Your Contact Details',
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                  icon: Icon(
                      _showContactForm
                          ? Icons.expand_less_rounded
                          : Icons.person_outline_rounded,
                      color: Colors.white,
                      size: 18),
                  onPressed: () =>
                      setState(() => _showContactForm = !_showContactForm),
                ),
                const SizedBox(width: 8),
                if (_handoverStatus != 'AGENT_JOINED' &&
                    _handoverStatus != 'QUEUED')
                  InkWell(
                    onTap: _requestHumanAgent,
                    borderRadius: BorderRadius.circular(8),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 7, vertical: 3),
                      decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(8)),
                      child: const Text('Live Agent',
                          style: TextStyle(
                              color: Colors.white,
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700)),
                    ),
                  ),
                const SizedBox(width: 6),
                IconButton(
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                  icon: const Icon(Icons.close_rounded,
                      color: Colors.white, size: 18),
                  onPressed: () {
                    _chatPollTimer?.cancel();
                    setState(() => _chatOpen = false);
                  },
                ),
              ],
            ),
          ),
          if (_showContactForm || _convId == null)
            Container(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
              decoration: const BoxDecoration(
                color: ShamiitPalette.softBg,
                border:
                    Border(bottom: BorderSide(color: ShamiitPalette.borderLight)),
              ),
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                          child: TextField(
                              controller: _chatNameCtrl,
                              decoration: const InputDecoration(
                                  hintText: 'Your Name',
                                  isDense: true,
                                  contentPadding: EdgeInsets.symmetric(
                                      horizontal: 8, vertical: 7)),
                              style: const TextStyle(fontSize: 12))),
                      const SizedBox(width: 6),
                      Expanded(
                          child: TextField(
                              controller: _chatPhoneCtrl,
                              decoration: const InputDecoration(
                                  hintText: 'Phone / WhatsApp',
                                  isDense: true,
                                  contentPadding: EdgeInsets.symmetric(
                                      horizontal: 8, vertical: 7)),
                              style: const TextStyle(fontSize: 12))),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                          child: TextField(
                              controller: _chatEmailCtrl,
                              decoration: const InputDecoration(
                                  hintText: 'Work Email',
                                  isDense: true,
                                  contentPadding: EdgeInsets.symmetric(
                                      horizontal: 8, vertical: 7)),
                              style: const TextStyle(fontSize: 12))),
                      if (_showContactForm)
                        TextButton(
                            onPressed: () =>
                                setState(() => _showContactForm = false),
                            child: const Text('Done',
                                style: TextStyle(fontSize: 11.5))),
                    ],
                  ),
                ],
              ),
            ),
          Expanded(
            child: ListView.builder(
              controller: _chatScrollCtrl,
              padding: const EdgeInsets.all(12),
              itemCount: _chatMsgs.length,
              itemBuilder: (_, i) {
                final m = _chatMsgs[i];
                final role = (m['role'] ?? 'ai').toLowerCase();
                final isUser = role == 'visitor';
                final isAgent = role == 'agent';
                return Align(
                  alignment:
                      isUser ? Alignment.centerRight : Alignment.centerLeft,
                  child: Container(
                    constraints: const BoxConstraints(maxWidth: 295),
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 9),
                    decoration: BoxDecoration(
                      color: isUser
                          ? ShamiitPalette.violet
                          : (isAgent
                              ? const Color(0xFFECFDF5)
                              : const Color(0xFFF1F5F9)),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (!isUser)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 2),
                            child: Text(
                              isAgent
                                  ? '${m['sender_name']} • Live Agent'
                                  : (m['sender_name'] ?? 'Shami AI Concierge'),
                              style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w800,
                                  color: isAgent
                                      ? const Color(0xFF059669)
                                      : ShamiitPalette.violet),
                            ),
                          ),
                        Text(m['text'] ?? '',
                            style: TextStyle(
                                fontSize: 12.5,
                                color: isUser
                                    ? Colors.white
                                    : ShamiitPalette.ink)),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(8),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _chatCtrl,
                    onSubmitted: (_) => _sendChat(),
                    decoration: const InputDecoration(
                        hintText: 'Ask Shami AI or type message...',
                        isDense: true),
                  ),
                ),
                const SizedBox(width: 6),
                IconButton.filled(
                  style: IconButton.styleFrom(
                      backgroundColor: ShamiitPalette.violet),
                  onPressed: _chatSending ? null : () => _sendChat(),
                  icon: _chatSending
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: Colors.white))
                      : const Icon(Icons.send_rounded, size: 17),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _NavButton extends StatelessWidget {
  final String label;
  final String route;
  final bool active;
  final VoidCallback onTap;
  const _NavButton({
    required this.label,
    required this.route,
    required this.active,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return ShamiitRouteLink(
      route: route,
      onTapOverride: onTap,
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 3),
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
        decoration: BoxDecoration(
          gradient: active ? ShamiitPalette.ctaGradient : null,
          borderRadius: BorderRadius.circular(10),
          boxShadow: active
              ? [
                  BoxShadow(
                      color: ShamiitPalette.violet.withValues(alpha: 0.35),
                      blurRadius: 14)
                ]
              : null,
        ),
        child: Text(
          label,
          style: ShamiitPalette.sans(
            fontSize: 13.2,
            fontWeight: active ? FontWeight.w700 : FontWeight.w500,
            color: Colors.white.withValues(alpha: active ? 1 : 0.9),
          ),
        ),
      ),
    );
  }
}

class _NavDropdownItem extends StatelessWidget {
  final String label;
  final bool active;
  final VoidCallback onTap;
  final List<(String, String)> items;
  final ValueChanged<String> onSelect;

  const _NavDropdownItem({
    required this.label,
    required this.active,
    required this.onTap,
    required this.items,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<String>(
      tooltip: label,
      color: ShamiitPalette.navyCard,
      offset: const Offset(0, 44),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: Colors.white.withValues(alpha: 0.14)),
      ),
      onSelected: onSelect,
      itemBuilder: (popupCtx) => items
          .map((it) => PopupMenuItem<String>(
                value: it.$2,
                child: ShamiitRouteLink(
                  route: it.$2,
                  onTapOverride: () => Navigator.pop(popupCtx, it.$2),
                  child: SizedBox(
                    width: 210,
                    child: Text(it.$1,
                        style: ShamiitPalette.sans(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: Colors.white)),
                  ),
                ),
              ))
          .toList(),
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 3),
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
        decoration: BoxDecoration(
          gradient: active ? ShamiitPalette.ctaGradient : null,
          borderRadius: BorderRadius.circular(10),
          boxShadow: active
              ? [
                  BoxShadow(
                      color: ShamiitPalette.violet.withValues(alpha: 0.35),
                      blurRadius: 14)
                ]
              : null,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: ShamiitPalette.sans(
                fontSize: 13.2,
                fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                color: Colors.white.withValues(alpha: active ? 1 : 0.9),
              ),
            ),
            const SizedBox(width: 4),
            Icon(Icons.keyboard_arrow_down_rounded,
                size: 16,
                color: Colors.white.withValues(alpha: active ? 1 : 0.72)),
          ],
        ),
      ),
    );
  }
}

class _FLink extends StatelessWidget {
  final String label;
  final String route;
  final VoidCallback onTap;
  final bool dim;
  const _FLink(this.label, this.route, this.onTap, {this.dim = false});

  @override
  Widget build(BuildContext context) {
    return ShamiitRouteLink(
      route: route,
      onTapOverride: onTap,
      child: Text(label,
          style: ShamiitPalette.sans(
              fontSize: dim ? 11.6 : 12.5,
              color: dim ? Colors.white54 : Colors.white70)),
    );
  }
}

class _FMeta extends StatelessWidget {
  final IconData icon;
  final String text;
  const _FMeta(this.icon, this.text);

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 15, color: ShamiitPalette.cyan),
        const SizedBox(width: 8),
        Expanded(
            child: Text(text,
                style: ShamiitPalette.sans(
                    fontSize: 12.1, color: Colors.white70, height: 1.35))),
      ],
    );
  }
}

class _FSocial extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  const _FSocial(this.icon, this.tooltip, this.onTap);

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.06),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
          ),
          child: Icon(icon, size: 17, color: Colors.white),
        ),
      ),
    );
  }
}

/// Shared inner-page dark futuristic hero matching D:\SHAMIIT\NEW ui
class ShamiitInnerHero extends StatelessWidget {
  final List<(String, String)> breadcrumbs;
  final String title;
  final String highlight;
  final String subtitle;
  final String primaryLabel;
  final VoidCallback onPrimary;
  final String secondaryLabel;
  final VoidCallback onSecondary;
  final List<(IconData, String, String)> stripItems;
  final String heroImageAsset;

  const ShamiitInnerHero({
    super.key,
    required this.breadcrumbs,
    required this.title,
    required this.highlight,
    required this.subtitle,
    required this.primaryLabel,
    required this.onPrimary,
    required this.secondaryLabel,
    required this.onSecondary,
    required this.stripItems,
    this.heroImageAsset = 'assets/images/hero_ecosystem_3d.jpg',
  });

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    final isWide = w >= 920;

    return Container(
      width: double.infinity,
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [Color(0xFF06091A), Color(0xFF080D22), Color(0xFF0C1432)],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ),
      ),
      child: Stack(
        children: [
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: const Alignment(0.6, -0.1),
                  radius: 0.72,
                  colors: [
                    ShamiitPalette.violet.withValues(alpha: 0.28),
                    ShamiitPalette.cyan.withValues(alpha: 0.08),
                    Colors.transparent,
                  ],
                ),
              ),
            ),
          ),
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1320),
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                    isWide ? 40 : 18, isWide ? 36 : 24, isWide ? 40 : 18, 32),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Wrap(
                      spacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: List.generate(breadcrumbs.length, (i) {
                        final b = breadcrumbs[i];
                        final isLast = i == breadcrumbs.length - 1;
                        return Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            InkWell(
                              onTap: isLast ? null : () => context.go(b.$2),
                              child: Text(
                                b.$1,
                                style: ShamiitPalette.sans(
                                  fontSize: 12.2,
                                  color: isLast
                                      ? Colors.white
                                      : Colors.white.withValues(alpha: 0.65),
                                  fontWeight:
                                      isLast ? FontWeight.w600 : FontWeight.w500,
                                ),
                              ),
                            ),
                            if (!isLast) ...[
                              const SizedBox(width: 6),
                              Icon(Icons.chevron_right_rounded,
                                  size: 14,
                                  color: Colors.white.withValues(alpha: 0.45)),
                            ],
                          ],
                        );
                      }),
                    ),
                    const SizedBox(height: 16),
                    if (isWide)
                      Row(
                        children: [
                          Expanded(flex: 6, child: _copy(isWide)),
                          const SizedBox(width: 28),
                          Expanded(flex: 5, child: _visual()),
                        ],
                      )
                    else ...[
                      _copy(isWide),
                      const SizedBox(height: 22),
                      _visual(),
                    ],
                    if (stripItems.isNotEmpty) ...[
                      const SizedBox(height: 26),
                      Container(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [
                              const Color(0xFF161E3E).withValues(alpha: 0.85),
                              const Color(0xFF0C122A).withValues(alpha: 0.92),
                            ],
                          ),
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(
                              color: Colors.white.withValues(alpha: 0.14)),
                        ),
                        child: LayoutBuilder(
                          builder: (context, c) {
                            final cols = c.maxWidth >= 920
                                ? stripItems.length.clamp(1, 4)
                                : (c.maxWidth >= 520 ? 2 : 1);
                            final cw = c.maxWidth / cols;
                            return Wrap(
                              children: List.generate(stripItems.length, (i) {
                                final s = stripItems[i];
                                return Container(
                                  width: cw,
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 18, vertical: 16),
                                  decoration: BoxDecoration(
                                    border: Border(
                                      right: (i + 1) % cols != 0
                                          ? BorderSide(
                                              color: Colors.white
                                                  .withValues(alpha: 0.08))
                                          : BorderSide.none,
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      Container(
                                        width: 36,
                                        height: 36,
                                        decoration: BoxDecoration(
                                          color: ShamiitPalette.violet
                                              .withValues(alpha: 0.18),
                                          borderRadius:
                                              BorderRadius.circular(10),
                                          border: Border.all(
                                              color: ShamiitPalette.purple
                                                  .withValues(alpha: 0.3)),
                                        ),
                                        child: Icon(s.$1,
                                            size: 18,
                                            color: const Color(0xFFC4B5FD)),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(s.$2,
                                                style: ShamiitPalette.sans(
                                                    fontSize: 13.5,
                                                    fontWeight: FontWeight.w700,
                                                    color: Colors.white)),
                                            Text(s.$3,
                                                style: ShamiitPalette.sans(
                                                    fontSize: 11.5,
                                                    color: const Color(
                                                        0xFFCBD5E1))),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                              }),
                            );
                          },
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

  Widget _copy(bool isWide) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text('$title ',
                style: ShamiitPalette.serif(
                    fontSize: isWide ? 50 : 34, color: Colors.white)),
            GradientText(highlight,
                gradient: ShamiitPalette.textLightGradient,
                style: ShamiitPalette.serif(
                    fontSize: isWide ? 50 : 34, fontStyle: FontStyle.italic)),
          ],
        ),
        const SizedBox(height: 14),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 540),
          child: Text(subtitle,
              style: ShamiitPalette.sans(
                  fontSize: 15.5,
                  color: const Color(0xFFD6DEEC),
                  height: 1.6)),
        ),
        const SizedBox(height: 22),
        Wrap(
          spacing: 12,
          runSpacing: 10,
          children: [
            ShamiitGradientButton(
                label: primaryLabel,
                gradient: const LinearGradient(
                    colors: [Color(0xFF7C3AED), Color(0xFF853BFF)]),
                onPressed: onPrimary),
            OutlinedButton.icon(
              onPressed: onSecondary,
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.white,
                side: BorderSide(color: Colors.white.withValues(alpha: 0.3)),
                backgroundColor: Colors.white.withValues(alpha: 0.05),
                padding:
                    const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
              ),
              icon: const Icon(Icons.play_arrow_rounded, size: 17),
              label: Text(secondaryLabel,
                  style: ShamiitPalette.sans(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: Colors.white)),
            ),
          ],
        ),
      ],
    );
  }

  Widget _visual() {
    return AspectRatio(
      aspectRatio: 16 / 9.2,
      child: ShaderMask(
        shaderCallback: (rect) => const RadialGradient(
          center: Alignment.center,
          radius: 0.72,
          colors: [Colors.white, Colors.white, Colors.transparent],
          stops: [0.0, 0.68, 1.0],
        ).createShader(rect),
        blendMode: BlendMode.dstIn,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(20),
          child: Image.asset(
            heroImageAsset,
            fit: BoxFit.cover,
            errorBuilder: (_, __, ___) => Image.asset(
              'assets/images/hero_ecosystem_3d.jpg',
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => const SizedBox.shrink(),
            ),
          ),
        ),
      ),
    );
  }
}
