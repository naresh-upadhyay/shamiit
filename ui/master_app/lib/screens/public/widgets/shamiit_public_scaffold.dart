import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shamiit_core/shamiit_core.dart' show ChatRichText;
import 'package:shamiit_core/config/app_config.dart';
import 'package:shamiit_core/services/master_api_service.dart';
import 'package:shamiit_core/utils/page_visibility_service.dart';
import 'package:shamiit_core/widgets/master_ui_kit.dart';
import 'package:url_launcher/url_launcher.dart';

import '../public_website_provider.dart';
import 'shamiit_design_tokens.dart';

/// Shared responsive scaffold for all 10+ SHAMIIT multi-page public routes.
/// Renders the unified midnight-navy header with active violet pill, dropdowns,
/// mobile drawer, conversion banner, 5-column dark footer, and live AI Concierge.
class ShamiitPublicScaffold extends ConsumerStatefulWidget {
  /// Active nav key: 'home', 'solutions', 'store', 'products', 'industries',
  /// 'portfolio', 'about', 'careers', 'contact', 'start-project'
  final String activeNav;
  final String? pageKey;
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
    this.pageKey,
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
  String _ringStatus = 'NONE';
  String? _assignedAgentName;
  String _assistantName = 'Shami AI Concierge';
  int _onlineAgentsCount = 0;
  bool _supportAvailable = true;
  bool _emailOtpSent = false;
  bool _emailOtpVerified = false;
  bool _sendingOtp = false;
  bool _verifyingOtp = false;
  String? _pendingQueryAfterVerify;
  Timer? _chatPollTimer;
  final List<Map<String, String>> _chatMsgs = [
    {
      'role': 'ai',
      'sender_name': 'Shami AI Concierge',
      'text':
          'Hi! Welcome to **SHAMIIT**. How can I help you today with **custom software**, **AI automation**, or **EduSHAMIIT Partner plans**?'
    }
  ];
  final _chatCtrl = TextEditingController();
  final _chatNameCtrl = TextEditingController();
  final _chatEmailCtrl = TextEditingController();
  final _chatPhoneCtrl = TextEditingController();
  final _chatOtpCtrl = TextEditingController();
  final _chatScrollCtrl = ScrollController();

  @override
  void initState() {
    super.initState();
    _loadChatBootstrap();
  }

  Future<void> _loadChatBootstrap() async {
    try {
      final res =
          await MasterApiService().get('/api/public/live-chat/bootstrap');
      final d = res['data'] as Map<String, dynamic>?;
      if (d == null || !mounted) return;
      final aName = (d['assistant_name'] ?? 'Shami AI Concierge').toString();
      setState(() {
        _assistantName = aName.isNotEmpty ? aName : 'Shami AI Concierge';
        _onlineAgentsCount = (d['online_agents_count'] as num?)?.toInt() ?? 0;
        _supportAvailable = d['support_available'] == true;
        if (_chatMsgs.length == 1 && _convId == null) {
          _chatMsgs[0]['sender_name'] = _assistantName;
        }
      });
    } catch (_) {}
  }

  @override
  void dispose() {
    _chatPollTimer?.cancel();
    _scrollCtrl.dispose();
    _chatCtrl.dispose();
    _chatNameCtrl.dispose();
    _chatEmailCtrl.dispose();
    _chatPhoneCtrl.dispose();
    _chatOtpCtrl.dispose();
    _chatScrollCtrl.dispose();
    super.dispose();
  }

  void _go(String route) {
    if (!shamiitShouldHandleNormalTap()) return;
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
    final fast = _handoverStatus == 'WAITING_FOR_AGENT' ||
        _handoverStatus == 'QUEUED' ||
        _handoverStatus == 'AGENT_JOINED' ||
        _ringStatus == 'RINGING';
    _chatPollTimer = Timer.periodic(Duration(seconds: fast ? 3 : 8), (_) {
      if (PageVisibilityService.instance.isVisible) {
        _pollChatMessages();
      }
    });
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
      if (data['ring_status'] != null) {
        _ringStatus = data['ring_status'].toString().toUpperCase();
      } else if (_handoverStatus == 'AI_ACTIVE' || _handoverStatus == 'AGENT_JOINED') {
        _ringStatus = 'NONE';
      }
      if (data['assistant_name'] != null) {
        _assistantName = data['assistant_name'].toString();
      }
      if (data['online_agents_count'] != null) {
        _onlineAgentsCount = (data['online_agents_count'] as num?)?.toInt() ?? _onlineAgentsCount;
      }
      if (data['support_available'] != null) {
        _supportAvailable = data['support_available'] == true;
      }
      _assignedAgentName = data['assigned_agent_name']?.toString();
      if (serverMsgs.isNotEmpty) {
        _chatMsgs
          ..clear()
          ..addAll(serverMsgs);
      }
    });
    _smoothScrollChat();
  }

  void _smoothScrollChat() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_chatScrollCtrl.hasClients) {
        _chatScrollCtrl.animateTo(
          _chatScrollCtrl.position.maxScrollExtent,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
        );
      }
    });
  }

  bool get _hasVerifiedVisitorContact {
    final nameOk = _chatNameCtrl.text.trim().length >= 2;
    final phoneOk = _chatPhoneCtrl.text.replaceAll(RegExp(r'\D'), '').length >= 7;
    final emailOk = _chatEmailCtrl.text.trim().contains('@') &&
        _chatEmailCtrl.text.trim().contains('.');
    return nameOk && phoneOk && emailOk && _emailOtpVerified;
  }

  bool _isSimpleGreeting(String msg) {
    final clean = msg.toLowerCase().trim().replaceAll(RegExp(r'[^a-z\s]'), '');
    return const {
      'hi',
      'hello',
      'hey',
      'hii',
      'helo',
      'good morning',
      'good afternoon',
      'good evening',
      'namaste',
      'jii',
      'ji',
    }.contains(clean);
  }

  Future<void> _sendVisitorOtp() async {
    final email = _chatEmailCtrl.text.trim();
    if (!email.contains('@') || !email.contains('.')) {
      showMasterToast(context, 'Enter a valid email address first.', isError: true);
      return;
    }
    setState(() => _sendingOtp = true);
    try {
      await MasterApiService().post('/api/public/live-chat/send-otp', {
        'channel': 'email',
        'target_value': email,
        if (_convId != null) 'conversation_id': _convId,
      });
      if (!mounted) return;
      setState(() => _emailOtpSent = true);
      showMasterToast(context, 'Verification OTP sent to $email.');
    } catch (e) {
      if (mounted) showMasterToast(context, e.toString(), isError: true);
    } finally {
      if (mounted) setState(() => _sendingOtp = false);
    }
  }

  Future<void> _verifyVisitorOtp() async {
    final email = _chatEmailCtrl.text.trim();
    final code = _chatOtpCtrl.text.trim();
    if (code.length < 4) {
      showMasterToast(context, 'Enter the verification OTP.', isError: true);
      return;
    }
    setState(() => _verifyingOtp = true);
    try {
      await MasterApiService().post('/api/public/live-chat/verify-otp', {
        'channel': 'email',
        'target_value': email,
        'otp_code': code,
        if (_convId != null) 'conversation_id': _convId,
      });
      if (!mounted) return;
      setState(() {
        _emailOtpVerified = true;
        _showContactForm = false;
      });
      showMasterToast(context, 'Verified! Answering your question now.');
      final queued = _pendingQueryAfterVerify;
      _pendingQueryAfterVerify = null;
      if (queued != null && queued.isNotEmpty) {
        await _sendChat(overrideMessage: queued, skipGateCheck: true);
      }
    } catch (e) {
      if (mounted) showMasterToast(context, e.toString(), isError: true);
    } finally {
      if (mounted) setState(() => _verifyingOtp = false);
    }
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
      final tok = _sessionToken != null
          ? '?session_token=${Uri.encodeQueryComponent(_sessionToken!)}'
          : '';
      final res = await MasterApiService()
          .post('/api/public/live-chat/$_convId/handover$tok', {
        if (_sessionToken != null) 'session_token': _sessionToken,
      });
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
      {bool requestHandover = false,
      String? overrideMessage,
      bool skipGateCheck = false}) async {
    final text = (overrideMessage ?? _chatCtrl.text).trim();
    if (text.isEmpty || _chatSending) return;
    if (overrideMessage == null) _chatCtrl.clear();

    if (!skipGateCheck &&
        !requestHandover &&
        !_isSimpleGreeting(text) &&
        !_hasVerifiedVisitorContact &&
        _convId == null) {
      setState(() {
        _chatMsgs.add({'role': 'visitor', 'sender_name': 'You', 'text': text});
        _chatMsgs.add({
          'role': 'ai',
          'sender_name': _assistantName,
          'text':
              'I would be happy to give you a crisp answer! First, please fill in your **Name**, **Mobile**, and verify your **Email OTP** below so our specialists can assist and follow up seamlessly.'
        });
        _pendingQueryAfterVerify = text;
        _showContactForm = true;
      });
      _smoothScrollChat();
      return;
    }

    final vName =
        _chatNameCtrl.text.trim().isNotEmpty ? _chatNameCtrl.text.trim() : 'Website Visitor';
    setState(() {
      _chatSending = true;
      _chatMsgs.add({'role': 'visitor', 'sender_name': vName, 'text': text});
    });
    _smoothScrollChat();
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
        final siteData = ref.read(publicWebsiteProvider);
        setState(() => _chatMsgs.add({
              'role': 'ai',
              'sender_name': 'Shami AI Concierge',
              'text': 'Reach our team directly at ${siteData.contactEmail} or ${siteData.contactPhone}.'
            }));
      }
    } finally {
      if (mounted) setState(() => _chatSending = false);
    }
  }

  String _cleanRoute(String raw) {
    var r = raw.trim();
    if (r.isEmpty) return '/';
    r = AppConfig.toRelativeIfSameOrigin(r);
    if (!r.startsWith('/')) r = '/$r';
    if (r.length > 1 && r.endsWith('/')) r = r.substring(0, r.length - 1);
    return r;
  }

  void _navigateOrExternal(String target, {bool external = false}) {
    final clean = target.trim();
    if (external ||
        ((clean.startsWith('http://') || clean.startsWith('https://')) &&
            !AppConfig.isSameOriginUrl(clean))) {
      _openExternal(clean);
      return;
    }
    _go(_cleanRoute(clean));
  }

  @override
  Widget build(BuildContext context) {
    final siteData = ref.watch(publicWebsiteProvider);
    final cart = ref.watch(cartProvider);
    final g = siteData.globalSettings;
    final h = siteData.headerSettings;
    final f = siteData.footerSettings;

    final brandName = '${h['brand_name'] ?? f['brand_name'] ?? 'SHAMIIT'}';
    final legalName = '${f['legal_name'] ?? h['legal_subtitle'] ?? g['legal_name'] ?? 'Shami Innovation and Technologies LLP'}';

    final navLabels = h['nav_labels'] is Map
        ? Map<String, dynamic>.from(h['nav_labels'] as Map)
        : const <String, dynamic>{};
    final showStoreTab = h['show_store_tab'] != false;
    final showCartIcon = h['show_cart_icon'] != false;
    final portalLabel = '${h['portal_label'] ?? 'Portal'}';
    final portalRoute = _cleanRoute('${h['portal_route'] ?? '/login'}');
    final headerCtaLabel = '${h['cta_label'] ?? 'Start a Project'}';
    final headerCtaRoute = _cleanRoute('${h['cta_route'] ?? '/start-a-project'}');
    final customNavLinks = (h['custom_links'] as List<dynamic>? ?? [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();

    final effectivePageKey = widget.pageKey ?? widget.activeNav;
    final bannerCfg = siteData.bannerFor(effectivePageKey);
    final showBanner = widget.showCtaBanner &&
        (bannerCfg == null || bannerCfg['show'] != false);

    final storeProducts = siteData.purchasableProducts;
    final platformProducts = siteData.dedicatedPlatformProducts;
    final pipelineProducts = siteData.pipelineProducts;

    final storeMenuEntries = <_MegaMenuEntry>[
      const _MegaMenuEntry(
        sectionHeader: 'COMMERCIAL SOFTWARE LICENSES',
        title: 'All Software Store',
        subtitle: 'One-time lifetime keys • Zero recurring fees',
        route: '/shop',
        icon: Icons.storefront_rounded,
        accent: ShamiitPalette.cyan,
        badge: 'Store',
      ),
      if (storeProducts.isEmpty) ...const [
        _MegaMenuEntry(
          title: 'Apna School – License',
          subtitle: 'School management + Google Drive sync',
          route: '/apna-school',
          icon: Icons.school_rounded,
          accent: Color(0xFF2563EB),
          badge: 'Purchasable',
        ),
        _MegaMenuEntry(
          title: 'Meri Gym – License (India / Global)',
          subtitle: 'Memberships, attendance & renewal alerts',
          route: '/meri-gym',
          icon: Icons.fitness_center_rounded,
          accent: Color(0xFFEA580C),
          badge: 'Purchasable',
        ),
        _MegaMenuEntry(
          title: 'Apni Coaching – License',
          subtitle: 'Batches, joining-date fee cycles & tests',
          route: '/apni-coaching',
          icon: Icons.menu_book_rounded,
          accent: Color(0xFF7C3AED),
          badge: 'Purchasable',
        ),
      ] else
        ...storeProducts.map((p) => _MegaMenuEntry(
              title: '${p['name'] ?? ''}',
              subtitle: '${p['short_desc'] ?? p['category'] ?? ''}',
              route: _cleanRoute('${p['href'] ?? '/shop'}'),
              icon: _megaProductIcon('${p['product_key'] ?? ''}'),
              accent: _megaProductColor('${p['product_key'] ?? ''}'),
              badge: 'Store SKU',
            )),
      _MegaMenuEntry(
        sectionHeader: 'CHECKOUT',
        title: cart.totalCount > 0
            ? 'Shopping Cart (${cart.totalCount} item${cart.totalCount == 1 ? '' : 's'})'
            : 'Shopping Cart & Order Checkout',
        subtitle: 'Review selected licenses and order reference',
        route: '/cart',
        icon: Icons.shopping_cart_checkout_rounded,
        accent: ShamiitPalette.violet,
      ),
    ];

    final productMenuEntries = <_MegaMenuEntry>[
      const _MegaMenuEntry(
        sectionHeader: 'ECOSYSTEM & DEDICATED PLATFORMS',
        title: 'All Products Ecosystem',
        subtitle: 'Store software, B2B platforms & R&D roadmap',
        route: '/products',
        icon: Icons.view_in_ar_rounded,
        accent: ShamiitPalette.violet,
      ),
      if (platformProducts.isEmpty) ...const [
        _MegaMenuEntry(
          title: 'EduSHAMIIT Cloud ERP',
          subtitle: 'Multi-tenant institutional OS & partner cloud',
          route: '/school-erp',
          icon: Icons.layers_rounded,
          accent: Color(0xFF0284C7),
          badge: 'Enterprise',
        ),
        _MegaMenuEntry(
          title: 'Kisan Mitra',
          subtitle: 'Multilingual AgriTech & Kisan Vision AI',
          route: '/kisan-mitra',
          icon: Icons.eco_rounded,
          accent: Color(0xFF16A34A),
          badge: 'AgriTech',
        ),
        _MegaMenuEntry(
          title: 'Offcampuscareer',
          subtitle: 'Dedicated portal on offcampuscareer.com',
          route: '/offcampuscareer',
          externalUrl: 'https://offcampuscareer.com',
          icon: Icons.work_outline_rounded,
          accent: Color(0xFFD97706),
          badge: 'offcampuscareer.com ↗',
        ),
      ] else
        ...platformProducts.map((p) {
          final ext = '${p['external_url'] ?? ''}'.trim();
          final pk = '${p['product_key'] ?? ''}';
          return _MegaMenuEntry(
            title: '${p['name'] ?? ''}',
            subtitle: ext.isNotEmpty
                ? 'Operated on ${ext.replaceFirst(RegExp(r'^https?://'), '')}'
                : '${p['short_desc'] ?? p['category'] ?? ''}',
            route: _cleanRoute('${p['href'] ?? '/products'}'),
            externalUrl: ext.isEmpty ? null : ext,
            icon: _megaProductIcon(pk),
            accent: _megaProductColor(pk),
            badge: ext.isNotEmpty
                ? '${ext.replaceFirst(RegExp(r'^https?://'), '')} ↗'
                : '${p['status'] ?? 'Platform'}',
          );
        }),
      if (pipelineProducts.isEmpty) ...const [
        _MegaMenuEntry(
          sectionHeader: 'INNOVATION PIPELINE & R&D',
          title: 'Apna Clinic',
          subtitle: 'Digital OPD & clinic workflow platform',
          route: '/products',
          icon: Icons.local_hospital_outlined,
          accent: Color(0xFFEC4899),
          badge: 'In Dev',
        ),
        _MegaMenuEntry(
          title: 'Parth AI (R&D)',
          subtitle: 'Applied AI lab & domain language systems',
          route: '/parth-ai',
          icon: Icons.psychology_outlined,
          accent: ShamiitPalette.violet,
          badge: 'R&D',
        ),
        _MegaMenuEntry(
          title: 'SHAMIIT Desktop Games',
          subtitle: 'Interactive & AI-tested casual game studio',
          route: '/desktop-games',
          icon: Icons.sports_esports_outlined,
          accent: Color(0xFF16A34A),
          badge: 'Research',
        ),
      ] else
        ...pipelineProducts.asMap().entries.map((entry) {
          final idx = entry.key;
          final p = entry.value;
          final pk = '${p['product_key'] ?? ''}';
          return _MegaMenuEntry(
            sectionHeader: idx == 0 ? 'INNOVATION PIPELINE & R&D' : null,
            title: '${p['name'] ?? ''}',
            subtitle: '${p['short_desc'] ?? p['category'] ?? ''}',
            route: _cleanRoute('${p['href'] ?? '/products'}'),
            icon: _megaProductIcon(pk),
            accent: _megaProductColor(pk),
            badge: '${p['status'] ?? 'R&D'}',
          );
        }),
    ];

    final width = MediaQuery.sizeOf(context).width;
    final isWide = width >= 1120;
    final isTablet = width >= 660;

    return Scaffold(
      backgroundColor: Colors.white,
      endDrawer: !isWide ? _buildMobileDrawer(legalName, brandName, storeProducts, platformProducts, pipelineProducts, showStoreTab) : null,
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
                      Semantics(
                        link: true,
                        label: '$brandName Home',
                        child: ShamiitRouteLink(
                          route: '/',
                          onTapOverride: () => _go('/'),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const ShamiitBrandMark(size: 36),
                            const SizedBox(width: 10),
                            ConstrainedBox(
                              constraints: BoxConstraints(
                                  maxWidth: isWide ? 215 : (isTablet ? 190 : 120)),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Flexible(
                                        child: Text(
                                          brandName,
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
                      ),
                      if (isWide) ...[
                        const SizedBox(width: 16),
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
                                _NavMegaDropdown(
                                  label: '${navLabels['solutions'] ?? 'Solutions'}',
                                  active: widget.activeNav == 'solutions',
                                  entries: const [
                                    _MegaMenuEntry(
                                      sectionHeader: 'ENGINEERING & SERVICES',
                                      title: 'Solutions Overview',
                                      subtitle: 'Architecture, AI automation & delivery',
                                      route: '/solutions',
                                      icon: Icons.auto_awesome_mosaic_outlined,
                                      accent: ShamiitPalette.violet,
                                    ),
                                    _MegaMenuEntry(
                                      title: 'All 32+ Services Catalogue',
                                      subtitle: 'Full searchable engineering service catalog',
                                      route: '/service',
                                      icon: Icons.design_services_outlined,
                                      accent: ShamiitPalette.cyan,
                                    ),
                                    _MegaMenuEntry(
                                      title: 'Custom Software Development',
                                      subtitle: 'Web, mobile & API backends built to scale',
                                      route: '/software-development',
                                      icon: Icons.code_rounded,
                                      accent: Color(0xFF2563EB),
                                    ),
                                    _MegaMenuEntry(
                                      title: 'Game & Interactive Dev',
                                      subtitle: 'Games, simulations & interactive UX',
                                      route: '/game-development',
                                      icon: Icons.sports_esports_outlined,
                                      accent: Color(0xFF16A34A),
                                    ),
                                  ],
                                  onSelect: (e) => _navigateOrExternal(e.route),
                                  onExternal: (u) => _openExternal(u),
                                ),
                                if (showStoreTab)
                                  _NavMegaDropdown(
                                    label: '${navLabels['store'] ?? 'Store'}',
                                    active: widget.activeNav == 'store',
                                    entries: storeMenuEntries,
                                    onSelect: (e) => _navigateOrExternal(e.route),
                                    onExternal: (u) => _openExternal(u),
                                  ),
                                _NavMegaDropdown(
                                  label: '${navLabels['products'] ?? 'Products'}',
                                  active: widget.activeNav == 'products',
                                  entries: productMenuEntries,
                                  onSelect: (e) => _navigateOrExternal(e.route),
                                  onExternal: (u) => _openExternal(u),
                                ),
                                _NavButton(
                                  label: '${navLabels['industries'] ?? 'Industries'}',
                                  route: '/industries',
                                  active: widget.activeNav == 'industries',
                                  onTap: () => _go('/industries'),
                                ),
                                _NavButton(
                                  label: '${navLabels['portfolio'] ?? 'Portfolio'}',
                                  route: '/portfolio',
                                  active: widget.activeNav == 'portfolio',
                                  onTap: () => _go('/portfolio'),
                                ),
                                _NavMegaDropdown(
                                  label: '${navLabels['about'] ?? 'About'}',
                                  active: widget.activeNav == 'about' ||
                                      widget.activeNav == 'careers' ||
                                      widget.activeNav == 'insights',
                                  entries: const [
                                    _MegaMenuEntry(
                                      sectionHeader: 'COMPANY & RESEARCH',
                                      title: 'About SHAMIIT',
                                      subtitle: 'Shami Innovation and Technologies LLP',
                                      route: '/about',
                                      icon: Icons.apartment_rounded,
                                      accent: ShamiitPalette.cyan,
                                    ),
                                    _MegaMenuEntry(
                                      title: 'Insights & Research Blog',
                                      subtitle: 'Technical articles, AI & AgriTech deep dives',
                                      route: '/blog',
                                      icon: Icons.article_outlined,
                                      accent: ShamiitPalette.violet,
                                    ),
                                    _MegaMenuEntry(
                                      title: 'Client Testimonials',
                                      subtitle: 'Verified institutional & B2B feedback',
                                      route: '/testimonial',
                                      icon: Icons.format_quote_rounded,
                                      accent: Color(0xFF16A34A),
                                    ),
                                    _MegaMenuEntry(
                                      title: 'Frequently Asked Questions',
                                      subtitle: 'Licensing, AI, timelines & delivery',
                                      route: '/faq',
                                      icon: Icons.help_outline_rounded,
                                      accent: Color(0xFFD97706),
                                    ),
                                    _MegaMenuEntry(
                                      title: 'Careers (Open Positions)',
                                      subtitle: 'Live roles from SHAMIIT HR recruitment',
                                      route: '/careers',
                                      icon: Icons.badge_outlined,
                                      accent: Color(0xFFEC4899),
                                    ),
                                    _MegaMenuEntry(
                                      title: 'Public Announcements',
                                      subtitle: 'Latest newsroom updates, launches & events',
                                      route: '/announcements',
                                      icon: Icons.campaign_outlined,
                                      accent: Color(0xFF7C3AED),
                                      badge: 'Newsroom',
                                    ),
                                  ],
                                  onSelect: (e) => _navigateOrExternal(e.route),
                                  onExternal: (u) => _openExternal(u),
                                ),
                                _NavButton(
                                  label: '${navLabels['contact'] ?? 'Contact'}',
                                  route: '/contact',
                                  active: widget.activeNav == 'contact',
                                  onTap: () => _go('/contact'),
                                ),
                                ...customNavLinks.map((cl) {
                                  final r = '${cl['route'] ?? '/'}';
                                  final ext = cl['external'] == true;
                                  return _NavButton(
                                    label: '${cl['label'] ?? 'Link'}',
                                    route: r,
                                    active: false,
                                    onTap: () => _navigateOrExternal(r, external: ext),
                                  );
                                }),
                              ],
                            ),
                          ),
                        ),
                        if (showCartIcon) ...[
                          const SizedBox(width: 8),
                          Semantics(
                            button: true,
                            label: 'Shopping Cart (${cart.totalCount} items)',
                            child: ShamiitRouteLink(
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
                          ),
                        ],
                        const SizedBox(width: 6),
                        ShamiitRouteLink(
                          route: portalRoute,
                          onTapOverride: () => _go(portalRoute),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 6),
                            child: Text(
                              portalLabel,
                              style: ShamiitPalette.sans(
                                  fontSize: 12.8,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.white70),
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        ShamiitGradientButton(
                          label: headerCtaLabel,
                          route: headerCtaRoute,
                          icon: Icons.arrow_forward_rounded,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 18, vertical: 10),
                          fontSize: 13,
                          borderRadius: 11,
                          onPressed: () => _go(headerCtaRoute),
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
      body: LayoutBuilder(
        builder: (context, bodyConstraints) {
          return Stack(
            children: [
              SelectionArea(
                child: SingleChildScrollView(
                  controller: _scrollCtrl,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      widget.child,
                      if (showBanner) _buildCtaBanner(isWide, bannerCfg),
                      ShamiitPublicFooter(
                        activeNav: widget.activeNav,
                        floatingChatSpacer: true,
                      ),
                    ],
                  ),
                ),
              ),
              // Floating AI Concierge (clamped safely so top is never clipped behind navbar)
              Positioned(
                right: 20,
                bottom: 20,
                top: 8,
                child: Align(
                  alignment: Alignment.bottomRight,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      if (_chatOpen)
                        _buildChatPanel(width, bodyConstraints.maxHeight),
                      MouseRegion(
                        cursor: SystemMouseCursors.click,
                        child: GestureDetector(
                          onTap: () {
                            setState(() => _chatOpen = !_chatOpen);
                            if (_chatOpen) {
                              _loadChatBootstrap();
                              if (_convId != null) {
                                _pollChatMessages();
                                _startChatPolling();
                              }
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
        ),
        ],
      );
        },
      ),
    );
  }

  Widget _buildMobileDrawer(
    String legalName,
    String brandName,
    List<Map<String, dynamic>> storeProducts,
    List<Map<String, dynamic>> platformProducts,
    List<Map<String, dynamic>> pipelineProducts,
    bool showStoreTab,
  ) {
    Widget sectionHead(String t) => Padding(
          padding: const EdgeInsets.fromLTRB(12, 14, 12, 4),
          child: Text(
            t,
            style: ShamiitPalette.sans(
              fontSize: 10.5,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.2,
              color: ShamiitPalette.cyan.withValues(alpha: 0.85),
            ),
          ),
        );

    Widget navTile(String label, String route, IconData icon, {bool external = false}) {
      return ShamiitRouteLink(
        route: route,
        onTapOverride: () {
          Navigator.pop(context);
          _navigateOrExternal(route, external: external);
        },
        child: ListTile(
          dense: true,
          leading: Icon(icon, color: ShamiitPalette.cyan, size: 19),
          title: Text(label,
              style: ShamiitPalette.sans(
                  fontSize: 13.5, fontWeight: FontWeight.w600, color: Colors.white)),
          trailing: external
              ? const Icon(Icons.open_in_new_rounded, size: 14, color: Colors.white60)
              : null,
        ),
      );
    }

    return Drawer(
      backgroundColor: ShamiitPalette.navy,
      child: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(14),
          children: [
            Row(
              children: [
                const ShamiitBrandMark(size: 32),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('$brandName®',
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
            const Divider(height: 24, color: Colors.white12),
            navTile('Home', '/', Icons.home_outlined),
            navTile('Solutions', '/solutions', Icons.auto_awesome_mosaic_outlined),
            navTile('All Services (32+)', '/service', Icons.design_services_outlined),
            if (showStoreTab) ...[
              sectionHead('SOFTWARE LICENSE STORE'),
              navTile('Commercial Software Store', '/shop', Icons.storefront_outlined),
              ...storeProducts.map((p) => navTile(
                    '${p['name'] ?? ''}',
                    _cleanRoute('${p['href'] ?? '/shop'}'),
                    _megaProductIcon('${p['product_key'] ?? ''}'),
                  )),
              navTile('Shopping Cart & Checkout', '/cart', Icons.shopping_cart_outlined),
            ],
            sectionHead('PLATFORMS & R&D ECOSYSTEM'),
            navTile('All Products Overview', '/products', Icons.view_in_ar_outlined),
            ...platformProducts.map((p) {
              final ext = '${p['external_url'] ?? ''}'.trim();
              return navTile(
                ext.isNotEmpty ? '${p['name'] ?? ''} (${ext.replaceFirst(RegExp(r'^https?://'), '')})' : '${p['name'] ?? ''}',
                ext.isNotEmpty ? ext : _cleanRoute('${p['href'] ?? '/products'}'),
                _megaProductIcon('${p['product_key'] ?? ''}'),
                external: ext.isNotEmpty,
              );
            }),
            ...pipelineProducts.map((p) => navTile(
                  '${p['name'] ?? ''} (${p['status'] ?? 'R&D'})',
                  _cleanRoute('${p['href'] ?? '/products'}'),
                  _megaProductIcon('${p['product_key'] ?? ''}'),
                )),
            sectionHead('COMPANY & ENGAGE'),
            navTile('Industries', '/industries', Icons.apartment_outlined),
            navTile('Portfolio', '/portfolio', Icons.work_outline_rounded),
            navTile('Insights & Blog', '/blog', Icons.article_outlined),
            navTile('Public Announcements', '/announcements', Icons.campaign_outlined),
            navTile('Testimonials', '/testimonial', Icons.format_quote_rounded),
            navTile('FAQ', '/faq', Icons.help_outline_rounded),
            navTile('About Us', '/about', Icons.info_outline_rounded),
            navTile('Careers', '/careers', Icons.badge_outlined),
            navTile('Contact', '/contact', Icons.mail_outline_rounded),
            navTile('Book a Meeting', '/book-a-meeting', Icons.calendar_month_outlined),
            navTile('Start a Project', '/start-a-project', Icons.rocket_launch_outlined),
            navTile('Partner Portal Login', '/login', Icons.lock_open_rounded),
          ],
        ),
      ),
    );
  }

  Widget _buildCtaBanner(bool isWide, Map<String, dynamic>? cfg) {
    final bTitle = '${cfg?['title'] ?? ''}'.trim().isNotEmpty
        ? '${cfg?['title']}'
        : widget.bannerTitle;
    final bHighlight = '${cfg?['highlight'] ?? ''}'.trim().isNotEmpty
        ? '${cfg?['highlight']}'
        : widget.bannerHighlight;
    final bSub = '${cfg?['subtitle'] ?? ''}'.trim().isNotEmpty
        ? '${cfg?['subtitle']}'
        : widget.bannerSub;
    final bBtn = '${cfg?['button_label'] ?? ''}'.trim().isNotEmpty
        ? '${cfg?['button_label']}'
        : widget.bannerButtonLabel;
    final bRoute = '${cfg?['button_route'] ?? ''}'.trim().isNotEmpty
        ? '${cfg?['button_route']}'
        : widget.bannerButtonRoute;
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
                    Text(bTitle,
                        style: ShamiitPalette.serif(
                            fontSize: isWide ? 30 : 23, color: Colors.white)),
                    GradientText(bHighlight,
                        gradient: ShamiitPalette.textLightGradient,
                        style: ShamiitPalette.serif(
                            fontSize: isWide ? 30 : 23,
                            fontStyle: FontStyle.italic)),
                  ],
                );
                final sub = Text(bSub,
                    style: ShamiitPalette.sans(
                        fontSize: 13.5,
                        color: Colors.white.withValues(alpha: 0.85),
                        height: 1.5));
                final btn = ShamiitRouteLink(
                  route: _cleanRoute(bRoute),
                  onTapOverride: () => _navigateOrExternal(bRoute),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 22, vertical: 14),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.14),
                          blurRadius: 16,
                          offset: const Offset(0, 6),
                        ),
                      ],
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.arrow_forward_rounded,
                            size: 17, color: ShamiitPalette.ink),
                        const SizedBox(width: 8),
                        Text(bBtn,
                            style: ShamiitPalette.sans(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                color: ShamiitPalette.ink)),
                      ],
                    ),
                  ),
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

  Widget _buildChatPanel(double width, double maxViewportHeight) {
    final safeHeight = math.min(540.0, math.max(300.0, maxViewportHeight - 86.0));
    return Container(
      width: width < 420 ? width - 32 : 400,
      height: safeHeight,
      margin: const EdgeInsets.only(bottom: 12),
      clipBehavior: Clip.antiAlias,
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
                            : (_handoverStatus == 'WAITING_FOR_AGENT' ||
                                    _handoverStatus == 'QUEUED' ||
                                    _ringStatus == 'RINGING'
                                ? 'Ringing Advisors • $_assistantName'
                                : _assistantName),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: ShamiitPalette.sans(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                            fontSize: 13),
                      ),
                      Text(
                        _handoverStatus == 'AGENT_JOINED'
                            ? 'Live Engineer active • AI standing by'
                            : (_handoverStatus == 'WAITING_FOR_AGENT' ||
                                    _handoverStatus == 'QUEUED' ||
                                    _ringStatus == 'RINGING'
                                ? 'Alerting team • Ask $_assistantName anytime'
                                : (_onlineAgentsCount > 0 || _supportAvailable
                                    ? '${_onlineAgentsCount > 0 ? _onlineAgentsCount : 1}+ Advisor(s) Online Now'
                                    : 'Fast AI answers or Live Agent')),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: ShamiitPalette.sans(
                            color: ShamiitPalette.cyan, fontSize: 10.5),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Contact & OTP Verification',
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                  icon: Icon(
                      _emailOtpVerified
                          ? Icons.verified_user_rounded
                          : (_showContactForm
                              ? Icons.expand_less_rounded
                              : Icons.person_outline_rounded),
                      color: _emailOtpVerified ? const Color(0xFF34D399) : Colors.white,
                      size: 18),
                  onPressed: () =>
                      setState(() => _showContactForm = !_showContactForm),
                ),
                const SizedBox(width: 8),
                if (_handoverStatus != 'AGENT_JOINED' &&
                    _handoverStatus != 'QUEUED' &&
                    _handoverStatus != 'WAITING_FOR_AGENT' &&
                    _ringStatus != 'RINGING')
                  InkWell(
                    onTap: _requestHumanAgent,
                    borderRadius: BorderRadius.circular(8),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                          color: const Color(0xFF10B981).withValues(alpha: 0.25),
                          border: Border.all(color: const Color(0xFF34D399).withValues(alpha: 0.6)),
                          borderRadius: BorderRadius.circular(8)),
                      child: Text(
                          _onlineAgentsCount > 0
                              ? 'Talk to Agent ($_onlineAgentsCount)'
                              : 'Talk to Agent',
                          style: const TextStyle(
                              color: Colors.white,
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700)),
                    ),
                  )
                else if (_handoverStatus == 'WAITING_FOR_AGENT' ||
                    _handoverStatus == 'QUEUED' ||
                    _ringStatus == 'RINGING')
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF59E0B).withValues(alpha: 0.28),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Text('Ringing...',
                        style: TextStyle(
                            color: Color(0xFFFDE68A),
                            fontSize: 10,
                            fontWeight: FontWeight.w700)),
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
          if (_showContactForm)
            Container(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
              decoration: const BoxDecoration(
                color: ShamiitPalette.softBg,
                border:
                    Border(bottom: BorderSide(color: ShamiitPalette.borderLight)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                          child: TextField(
                              controller: _chatNameCtrl,
                              decoration: const InputDecoration(
                                  hintText: 'Full Name *',
                                  isDense: true,
                                  contentPadding: EdgeInsets.symmetric(
                                      horizontal: 8, vertical: 7)),
                              style: const TextStyle(fontSize: 12))),
                      const SizedBox(width: 6),
                      Expanded(
                          child: TextField(
                              controller: _chatPhoneCtrl,
                              keyboardType: TextInputType.phone,
                              decoration: const InputDecoration(
                                  hintText: 'Mobile / WhatsApp *',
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
                              keyboardType: TextInputType.emailAddress,
                              enabled: !_emailOtpVerified,
                              decoration: InputDecoration(
                                  hintText: 'Work Email *',
                                  isDense: true,
                                  suffixIcon: _emailOtpVerified
                                      ? const Icon(Icons.verified, size: 15, color: Color(0xFF10B981))
                                      : null,
                                  contentPadding: const EdgeInsets.symmetric(
                                      horizontal: 8, vertical: 7)),
                              style: const TextStyle(fontSize: 12))),
                      const SizedBox(width: 6),
                      if (!_emailOtpVerified)
                        TextButton(
                          onPressed: _sendingOtp ? null : _sendVisitorOtp,
                          child: Text(
                            _sendingOtp
                                ? 'Sending...'
                                : (_emailOtpSent ? 'Resend' : 'Send OTP'),
                            style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                          ),
                        ),
                    ],
                  ),
                  if (_emailOtpSent && !_emailOtpVerified) ...[
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _chatOtpCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              hintText: 'Enter 6-digit Email OTP',
                              isDense: true,
                              contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 7),
                            ),
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                        const SizedBox(width: 6),
                        ElevatedButton(
                          onPressed: _verifyingOtp ? null : _verifyVisitorOtp,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: ShamiitPalette.violet,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                            minimumSize: Size.zero,
                          ),
                          child: Text(_verifyingOtp ? '...' : 'Verify & Ask', style: const TextStyle(fontSize: 11.5)),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          Expanded(
            child: ListView.builder(
              controller: _chatScrollCtrl,
              physics: const ClampingScrollPhysics(),
              padding: const EdgeInsets.all(12),
              itemCount: _chatMsgs.length + (_chatSending ? 1 : 0),
              itemBuilder: (_, i) {
                if (i == _chatMsgs.length) {
                  return Align(
                    alignment: Alignment.centerRight,
                    child: Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF5F3FF),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: ShamiitPalette.violet.withValues(alpha: 0.25)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const SizedBox(
                            width: 13,
                            height: 13,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: ShamiitPalette.violet,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            '$_assistantName is thinking...',
                            style: const TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: ShamiitPalette.violet,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }
                final m = _chatMsgs[i];
                final role = (m['role'] ?? 'ai').toLowerCase();
                final isUser = role == 'visitor';
                final isAgent = role == 'agent';
                if (role == 'system') {
                  return Center(
                    child: Container(
                      margin: const EdgeInsets.symmetric(vertical: 6),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: const Color(0xFFE0F2FE),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        m['text'] ?? '',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                            fontSize: 11,
                            color: Color(0xFF0369A1),
                            fontWeight: FontWeight.w600),
                      ),
                    ),
                  );
                }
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
                                  : (m['sender_name'] ?? _assistantName),
                              style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w800,
                                  color: isAgent
                                      ? const Color(0xFF059669)
                                      : ShamiitPalette.violet),
                            ),
                          ),
                        ChatRichText(
                          text: m['text'] ?? '',
                          baseStyle: TextStyle(
                            fontSize: 12.5,
                            height: 1.42,
                            color: isUser ? Colors.white : ShamiitPalette.ink,
                          ),
                          accentColor:
                              isUser ? Colors.white : ShamiitPalette.violet,
                        ),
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
                    decoration: InputDecoration(
                        hintText: 'Ask $_assistantName or request a live agent...',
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

/// Shared 5-column dark footer matching the Company Home Page across all public,
/// EduSHAMIIT feature showcase, partner onboarding, and tracker screens.
class ShamiitPublicFooter extends ConsumerWidget {
  final String activeNav;
  final bool floatingChatSpacer;

  const ShamiitPublicFooter({
    super.key,
    this.activeNav = '',
    this.floatingChatSpacer = false,
  });

  static String _cleanFooterRoute(String raw) {
    var r = raw.trim();
    if (r.isEmpty) return '/';
    r = AppConfig.toRelativeIfSameOrigin(r);
    if (!r.startsWith('/')) r = '/$r';
    if (r.length > 1 && r.endsWith('/')) r = r.substring(0, r.length - 1);
    return r;
  }

  static Future<void> _navigateOrExternalFooter(
    BuildContext context,
    String target, {
    bool external = false,
  }) async {
    final clean = target.trim();
    if (external ||
        ((clean.startsWith('http://') || clean.startsWith('https://')) &&
            !AppConfig.isSameOriginUrl(clean))) {
      final uri = Uri.tryParse(clean);
      if (uri != null) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      }
      return;
    }
    if (context.mounted) {
      context.go(_cleanFooterRoute(clean));
    }
  }

  static IconData _socialIcon(String? name) {
    switch ((name ?? '').toLowerCase().trim()) {
      case 'linkedin':
        return Icons.work_outline_rounded;
      case 'youtube':
        return Icons.play_circle_outline_rounded;
      case 'facebook':
        return Icons.public_rounded;
      case 'whatsapp':
        return Icons.chat_bubble_outline_rounded;
      case 'x':
      case 'twitter':
        return Icons.alternate_email_rounded;
      case 'instagram':
        return Icons.camera_alt_outlined;
      case 'github':
        return Icons.code_rounded;
      default:
        return Icons.open_in_new_rounded;
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final width = MediaQuery.sizeOf(context).width;
    final isWide = width >= 960;
    final siteData = ref.watch(publicWebsiteProvider);
    final g = siteData.globalSettings;
    final h = siteData.headerSettings;
    final footerCfg = siteData.footerSettings;

    final brandName = '${h['brand_name'] ?? footerCfg['brand_name'] ?? 'SHAMIIT'}';
    final legalName =
        '${footerCfg['legal_name'] ?? h['legal_subtitle'] ?? g['legal_name'] ?? 'Shami Innovation and Technologies LLP'}';
    final tagline =
        '${footerCfg['tagline'] ?? g['tagline'] ?? 'Imagine Beyond Imagination.\nEngineer Beyond Expectations.'}';
    final footerDesc = '${footerCfg['description'] ?? ''}';
    final location =
        '${footerCfg['location'] ?? g['location_full'] ?? 'Greater Noida, Uttar Pradesh, India'}';
    final llpinRaw = '${footerCfg['llpin_label'] ?? ''}';
    final llpinLabel = llpinRaw.isNotEmpty
        ? llpinRaw
        : 'MCA Registered LLP • LLPIN: ${g['llpin'] ?? 'ABZ-3395'}';
    final email = siteData.contactEmail;
    final phone = siteData.contactPhone;

    final quickLinks = (footerCfg['quick_links'] as List<dynamic>? ?? [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    final effectiveQuick = quickLinks.isNotEmpty
        ? quickLinks
        : const [
            {'label': 'Solutions', 'route': '/solutions'},
            {'label': 'Software Store', 'route': '/shop'},
            {'label': 'All Products', 'route': '/products'},
            {'label': 'Industries', 'route': '/industries'},
            {'label': 'Portfolio', 'route': '/portfolio'},
            {'label': 'Public Announcements', 'route': '/announcements'},
            {'label': 'Insights & Blogs', 'route': '/blog'},
            {'label': 'FAQ', 'route': '/faq'},
            {'label': 'Testimonials', 'route': '/testimonial'},
            {'label': 'About Us', 'route': '/about'},
            {'label': 'Careers', 'route': '/careers'},
            {'label': 'Contact', 'route': '/contact'},
          ];

    final productLinks = (footerCfg['product_links'] as List<dynamic>? ?? [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    final effectiveProd = productLinks.isNotEmpty
        ? productLinks
        : const [
            {'label': 'Apna School (Store)', 'route': '/apna-school', 'external': false},
            {'label': 'Meri Gym (Store)', 'route': '/meri-gym', 'external': false},
            {'label': 'Apni Coaching (Store)', 'route': '/apni-coaching', 'external': false},
            {'label': 'EduSHAMIIT Cloud ERP', 'route': '/school-erp', 'external': false},
            {'label': 'Kisan Mitra', 'route': '/kisan-mitra', 'external': false},
            {'label': 'Offcampuscareer ↗', 'route': 'https://offcampuscareer.com', 'external': true},
            {'label': 'Parth AI (R&D)', 'route': '/parth-ai', 'external': false},
            {'label': 'SHAMIIT Games', 'route': '/desktop-games', 'external': false},
          ];

    final legalLinks = (footerCfg['legal_links'] as List<dynamic>? ?? [])
        .whereType<Map>()
        .map((e) {
          final m = Map<String, dynamic>.from(e);
          final route = '${m['route'] ?? ''}'.trim();
          if (route == '/partner/login' || route == '/platform/login') {
            m['label'] = 'Partner Activation';
            m['route'] = '/activate-partner';
          }
          return m;
        })
        .toList();
    final effectiveLegal = legalLinks.isNotEmpty
        ? legalLinks
        : const [
            {'label': 'Privacy Policy', 'route': '/privacy-policy'},
            {'label': 'App Privacy Policy', 'route': '/app-privacy-policy'},
            {'label': 'Terms & Conditions', 'route': '/terms-of-service'},
            {'label': 'Refund Policy', 'route': '/refund-policy'},
            {'label': 'Disclaimer', 'route': '/disclaimer'},
            {'label': 'Blogs', 'route': '/blog'},
            {'label': 'FAQ', 'route': '/faq'},
            {'label': 'Cart', 'route': '/cart'},
            {'label': 'Partner Activation', 'route': '/activate-partner'},
          ];

    final socials = (footerCfg['socials'] as List<dynamic>? ?? [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    final effectiveSocials = socials.isNotEmpty
        ? socials
        : [
            {'name': 'LinkedIn', 'href': 'https://www.linkedin.com/company/shamiit', 'icon': 'linkedin'},
            {'name': 'YouTube', 'href': 'https://www.youtube.com/@shamiitltd', 'icon': 'youtube'},
            {'name': 'Facebook', 'href': 'https://www.facebook.com/shamiit', 'icon': 'facebook'},
            {'name': 'WhatsApp', 'href': siteData.whatsappHref, 'icon': 'whatsapp'},
          ];

    final copyrightText = '${footerCfg['copyright_text'] ?? '© 2026 $legalName ($brandName). All rights reserved.'}';
    final quickTitle = '${footerCfg['quick_links_title'] ?? 'Quick Links'}';
    final prodTitle = '${footerCfg['product_links_title'] ?? 'Platforms & Store'}';
    final connectTitle = '${footerCfg['connect_title'] ?? 'Connect & Legal'}';
    final socialTitle = '${footerCfg['social_title'] ?? 'Follow Us'}';

    Widget qLink(String label, String route, {bool external = false}) {
      final clean = external ? route : _cleanFooterRoute(route);
      final isAct = !external &&
          ((activeNav == 'store' && (clean == '/shop' || clean == '/store')) ||
              (activeNav.isNotEmpty && clean == '/$activeNav'));
      return ShamiitRouteLink(
        route: clean,
        onTapOverride: () =>
            _navigateOrExternalFooter(context, route, external: external),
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

    final splitIdx = (effectiveQuick.length / 2).ceil();
    final qLeft = effectiveQuick.take(splitIdx).toList();
    final qRight = effectiveQuick.skip(splitIdx).toList();

    return Container(
      color: const Color(0xFF070B1E),
      padding: EdgeInsets.fromLTRB(
        isWide ? 40 : 18,
        48,
        isWide ? 40 : 18,
        floatingChatSpacer ? 86 : 48,
      ),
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
                                Text('$brandName®',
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
                      if (footerDesc.trim().isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Text(
                          footerDesc,
                          style: ShamiitPalette.sans(
                              fontSize: 11.4,
                              color: Colors.white54,
                              height: 1.45),
                        ),
                      ],
                    ],
                  );
                  final quickCol = Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(quickTitle,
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
                            children: qLeft
                                .map((it) => Padding(
                                      padding: const EdgeInsets.only(bottom: 6),
                                      child: qLink('${it['label'] ?? ''}', '${it['route'] ?? '/'}',
                                          external: it['external'] == true),
                                    ))
                                .toList(),
                          ),
                          if (qRight.isNotEmpty)
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: qRight
                                  .map((it) => Padding(
                                        padding: const EdgeInsets.only(bottom: 6),
                                        child: qLink('${it['label'] ?? ''}', '${it['route'] ?? '/'}',
                                            external: it['external'] == true),
                                      ))
                                  .toList(),
                            ),
                        ],
                      ),
                    ],
                  );
                  final prodCol = Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(prodTitle,
                          style: ShamiitPalette.sans(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: Colors.white)),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 12,
                        runSpacing: 6,
                        children: effectiveProd.map((it) {
                          final route = '${it['route'] ?? '/products'}';
                          final ext = it['external'] == true ||
                              (route.startsWith('http') &&
                                  !AppConfig.isSameOriginUrl(route));
                          return _FLink(
                            '${it['label'] ?? ''}',
                            route,
                            () => _navigateOrExternalFooter(context, route, external: ext),
                          );
                        }).toList(),
                      ),
                    ],
                  );
                  final metaCol = Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(connectTitle,
                          style: ShamiitPalette.sans(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: Colors.white)),
                      const SizedBox(height: 10),
                      _FMeta(Icons.location_on_outlined, location),
                      const SizedBox(height: 7),
                      _FMeta(Icons.account_balance_outlined, llpinLabel),
                      const SizedBox(height: 7),
                      _FMeta(Icons.email_outlined, email),
                      const SizedBox(height: 7),
                      _FMeta(Icons.phone_outlined, phone),
                    ],
                  );
                  final socialCol = Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(socialTitle,
                          style: ShamiitPalette.sans(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: Colors.white)),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: effectiveSocials
                            .map((s) {
                              final href = '${s['href'] ?? AppConfig.portalOrigin}';
                              return _FSocial(
                                _socialIcon('${s['icon'] ?? s['name'] ?? ''}'),
                                '${s['name'] ?? 'Social'}',
                                href,
                                () => _navigateOrExternalFooter(context, href, external: true),
                              );
                            })
                            .toList(),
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
                    copyrightText,
                    style: ShamiitPalette.sans(fontSize: 12, color: Colors.white54),
                  ),
                  Wrap(
                    spacing: 14,
                    runSpacing: 8,
                    children: effectiveLegal.map((it) {
                      final r = '${it['route'] ?? '/'}';
                      final ext = it['external'] == true ||
                          (r.startsWith('http') &&
                              !AppConfig.isSameOriginUrl(r));
                      return _FLink(
                        '${it['label'] ?? ''}',
                        r,
                        () => _navigateOrExternalFooter(context, r, external: ext),
                        dim: true,
                      );
                    }).toList(),
                  ),
                ],
              ),
            ],
          ),
        ),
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

IconData _megaProductIcon(String key) {
  final k = key.toLowerCase();
  if (k.contains('school') && !k.contains('erp')) return Icons.school_rounded;
  if (k.contains('gym')) return Icons.fitness_center_rounded;
  if (k.contains('coach')) return Icons.menu_book_rounded;
  if (k.contains('erp')) return Icons.layers_rounded;
  if (k.contains('kisan')) return Icons.eco_rounded;
  if (k.contains('career')) return Icons.work_outline_rounded;
  if (k.contains('clinic')) return Icons.local_hospital_outlined;
  if (k.contains('parth') || k.contains('ai')) return Icons.psychology_outlined;
  if (k.contains('game')) return Icons.sports_esports_outlined;
  return Icons.apps_rounded;
}

Color _megaProductColor(String key) {
  final k = key.toLowerCase();
  if (k.contains('gym')) return const Color(0xFFEA580C);
  if (k.contains('coach')) return const Color(0xFF7C3AED);
  if (k.contains('kisan')) return const Color(0xFF16A34A);
  if (k.contains('career')) return const Color(0xFFD97706);
  if (k.contains('erp')) return const Color(0xFF0284C7);
  if (k.contains('clinic')) return const Color(0xFFEC4899);
  if (k.contains('game')) return const Color(0xFF16A34A);
  return ShamiitPalette.violet;
}

class _MegaMenuEntry {
  final String? sectionHeader;
  final String title;
  final String subtitle;
  final String route;
  final String? externalUrl;
  final IconData icon;
  final Color accent;
  final String? badge;

  const _MegaMenuEntry({
    this.sectionHeader,
    required this.title,
    required this.subtitle,
    required this.route,
    this.externalUrl,
    required this.icon,
    required this.accent,
    this.badge,
  });
}

class _NavMegaDropdown extends StatelessWidget {
  final String label;
  final bool active;
  final List<_MegaMenuEntry> entries;
  final ValueChanged<_MegaMenuEntry> onSelect;
  final ValueChanged<String> onExternal;

  const _NavMegaDropdown({
    required this.label,
    required this.active,
    required this.entries,
    required this.onSelect,
    required this.onExternal,
  });

  @override
  Widget build(BuildContext context) {
    final menuItems = <PopupMenuEntry<int>>[];
    for (var i = 0; i < entries.length; i++) {
      final e = entries[i];
      if (e.sectionHeader != null && e.sectionHeader!.isNotEmpty) {
        if (i > 0) {
          menuItems.add(const PopupMenuDivider(height: 8));
        }
        menuItems.add(PopupMenuItem<int>(
          enabled: false,
          height: 24,
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 2),
          child: Text(
            e.sectionHeader!,
            style: ShamiitPalette.sans(
              fontSize: 10.2,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.2,
              color: ShamiitPalette.cyan.withValues(alpha: 0.9),
            ),
          ),
        ));
      }
      final linkTargetRoute = (e.externalUrl != null && e.externalUrl!.isNotEmpty)
          ? e.externalUrl!
          : e.route;
      menuItems.add(PopupMenuItem<int>(
        value: i,
        height: 54,
        padding: EdgeInsets.zero,
        child: ShamiitRouteLink(
          route: linkTargetRoute,
          onTapOverride: () => Navigator.pop(context, i),
          child: Container(
            width: 404,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            child: Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: e.accent.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(9),
                    border: Border.all(color: e.accent.withValues(alpha: 0.32)),
                  ),
                  child: Icon(e.icon, size: 17, color: Colors.white),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              e.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: ShamiitPalette.sans(
                                fontSize: 13.2,
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                              ),
                            ),
                          ),
                          if (e.badge != null && e.badge!.isNotEmpty) ...[
                            const SizedBox(width: 7),
                            InkWell(
                              onTap: e.externalUrl != null
                                  ? () {
                                      Navigator.pop(context);
                                      onExternal(e.externalUrl!);
                                    }
                                  : null,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 7, vertical: 2),
                                decoration: BoxDecoration(
                                  color: e.externalUrl != null
                                      ? ShamiitPalette.cyan.withValues(alpha: 0.18)
                                      : e.accent.withValues(alpha: 0.22),
                                  borderRadius: BorderRadius.circular(99),
                                  border: Border.all(
                                    color: (e.externalUrl != null
                                            ? ShamiitPalette.cyan
                                            : e.accent)
                                        .withValues(alpha: 0.4),
                                  ),
                                ),
                                child: Text(
                                  e.badge!,
                                  style: ShamiitPalette.sans(
                                    fontSize: 9.8,
                                    fontWeight: FontWeight.w800,
                                    color: e.externalUrl != null
                                        ? ShamiitPalette.cyan
                                        : Colors.white,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 1),
                      Text(
                        e.subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: ShamiitPalette.sans(
                          fontSize: 11.1,
                          color: Colors.white60,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ));
    }

    return PopupMenuButton<int>(
      tooltip: label,
      color: ShamiitPalette.navyCard,
      constraints: const BoxConstraints(minWidth: 396, maxWidth: 428),
      offset: const Offset(0, 46),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: Colors.white.withValues(alpha: 0.16)),
      ),
      onSelected: (idx) {
        if (idx < 0 || idx >= entries.length) return;
        final e = entries[idx];
        final target = (e.externalUrl != null && e.externalUrl!.isNotEmpty)
            ? e.externalUrl!
            : e.route;
        if (shamiitIsNewTabModifierPressed()) {
          if (!shamiitWasNewTabJustTriggered()) {
            shamiitMarkNewTabTriggered();
            shamiitOpenInNewTab(target);
          }
          return;
        }
        if (shamiitWasNewTabJustTriggered()) return;
        onSelect(e);
      },
      itemBuilder: (_) => menuItems,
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
  final String route;
  final VoidCallback onTap;
  const _FSocial(this.icon, this.tooltip, this.route, this.onTap);

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: ShamiitRouteLink(
        route: route,
        onTapOverride: onTap,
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
  final String? primaryRoute;
  final String secondaryLabel;
  final VoidCallback onSecondary;
  final String? secondaryRoute;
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
    this.primaryRoute,
    required this.secondaryLabel,
    required this.onSecondary,
    this.secondaryRoute,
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
                            Flexible(
                              fit: FlexFit.loose,
                              child: isLast
                                  ? Text(
                                      b.$1,
                                      style: ShamiitPalette.sans(
                                        fontSize: 12.2,
                                        color: Colors.white,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    )
                                  : ShamiitRouteLink(
                                      route: b.$2,
                                      onTapOverride: () =>
                                          shamiitSmartNavigate(context, b.$2),
                                      child: Text(
                                        b.$1,
                                        style: ShamiitPalette.sans(
                                          fontSize: 12.2,
                                          color: Colors.white
                                              .withValues(alpha: 0.65),
                                          fontWeight: FontWeight.w500,
                                        ),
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
                route: primaryRoute,
                gradient: const LinearGradient(
                    colors: [Color(0xFF7C3AED), Color(0xFF853BFF)]),
                onPressed: onPrimary),
            if (secondaryRoute != null && secondaryRoute!.isNotEmpty)
              ShamiitRouteLink(
                route: secondaryRoute!,
                onTapOverride: onSecondary,
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.05),
                    borderRadius: BorderRadius.circular(12),
                    border:
                        Border.all(color: Colors.white.withValues(alpha: 0.3)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.play_arrow_rounded,
                          size: 17, color: Colors.white),
                      const SizedBox(width: 8),
                      Text(secondaryLabel,
                          style: ShamiitPalette.sans(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              color: Colors.white)),
                    ],
                  ),
                ),
              )
            else
              OutlinedButton.icon(
                onPressed: () {
                  if (!shamiitShouldHandleNormalTap()) return;
                  onSecondary();
                },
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
