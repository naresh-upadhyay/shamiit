import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shamiit_core/services/master_api_service.dart';
import 'package:shamiit_core/widgets/master_ui_kit.dart';
import 'package:shamiit_core/widgets/pagination/app_pagination_bar.dart';
import 'package:url_launcher/url_launcher.dart';

import 'public_website_provider.dart';
import 'widgets/shamiit_design_tokens.dart';
import 'widgets/shamiit_public_scaffold.dart';

const Map<String, ({String label, IconData icon, Color accent})> _kCatMeta = {
  'company_news': (
    label: 'Company News',
    icon: Icons.newspaper_outlined,
    accent: Color(0xFF4F46E5),
  ),
  'product_launches': (
    label: 'Product & Launches',
    icon: Icons.rocket_launch_outlined,
    accent: Color(0xFF6D28D9),
  ),
  'product_launch': (
    label: 'Product & Launches',
    icon: Icons.rocket_launch_outlined,
    accent: Color(0xFF6D28D9),
  ),
  'product_updates': (
    label: 'Product Updates',
    icon: Icons.auto_awesome_outlined,
    accent: Color(0xFF7C3AED),
  ),
  'company_updates': (
    label: 'Company Updates',
    icon: Icons.campaign_outlined,
    accent: Color(0xFF4F46E5),
  ),
  'company_update': (
    label: 'Company Updates',
    icon: Icons.campaign_outlined,
    accent: Color(0xFF4F46E5),
  ),
  'partnerships': (
    label: 'Partnerships & Collaborations',
    icon: Icons.handshake_outlined,
    accent: Color(0xFF0284C7),
  ),
  'partnership': (
    label: 'Partnerships',
    icon: Icons.handshake_outlined,
    accent: Color(0xFF0284C7),
  ),
  'events': (
    label: 'Events & Webinars',
    icon: Icons.event_note_outlined,
    accent: Color(0xFF7C3AED),
  ),
  'event': (
    label: 'Events',
    icon: Icons.event_note_outlined,
    accent: Color(0xFF7C3AED),
  ),
  'awards': (
    label: 'Awards & Achievements',
    icon: Icons.emoji_events_outlined,
    accent: Color(0xFFD97706),
  ),
  'careers': (
    label: 'Careers & Recruitment',
    icon: Icons.work_outline_rounded,
    accent: Color(0xFF059669),
  ),
  'press_releases': (
    label: 'Press Releases',
    icon: Icons.feed_outlined,
    accent: Color(0xFF2563EB),
  ),
  'important_notices': (
    label: 'Important Notices',
    icon: Icons.info_outline_rounded,
    accent: Color(0xFFD97706),
  ),
  'important_notice': (
    label: 'Important Notices',
    icon: Icons.info_outline_rounded,
    accent: Color(0xFFD97706),
  ),
  'technology': (
    label: 'Technology & Innovation',
    icon: Icons.memory_rounded,
    accent: Color(0xFF0EA5E9),
  ),
  'platform_update': (
    label: 'Platform Update',
    icon: Icons.auto_awesome_outlined,
    accent: Color(0xFF6D28D9),
  ),
};

const Map<String, String> _kDefaultDivisionLabels = {
  'corporate': 'SHAMIIT Corporate',
  'edushamiit': 'EduSHAMIIT ERP',
  'apna_school': 'Apna School',
  'meri_gym': 'Meri Gym',
  'apni_coaching': 'Apni Coaching',
  'kisan_mitra': 'Kisan Mitra AI',
  'offcampuscareer': 'Offcampuscareer',
  'parth_ai': 'Parth AI',
  'shamiit_games': 'SHAMIIT Games',
  'custom_ai': 'Custom AI & Software',
};

String _normalizeCategoryParam(String? raw) {
  final c = (raw ?? '').trim().toLowerCase().replaceAll('-', '_').replaceAll(' ', '_');
  if (c.isEmpty || c == 'all') return 'all';
  switch (c) {
    case 'product_launch':
      return 'product_launches';
    case 'company_update':
      return 'company_updates';
    case 'partnership':
      return 'partnerships';
    case 'event':
      return 'events';
    case 'important_notice':
      return 'important_notices';
    default:
      return c;
  }
}

String _categoryRouteSlug(String code) {
  final n = _normalizeCategoryParam(code);
  if (n == 'all') return '';
  return n.replaceAll('_', '-');
}

IconData _iconFromName(String? raw) {
  switch ((raw ?? '').trim().toLowerCase()) {
    case 'rocket':
    case 'rocket_launch':
      return Icons.rocket_launch_outlined;
    case 'campaign':
    case 'megaphone':
      return Icons.campaign_outlined;
    case 'handshake':
      return Icons.handshake_outlined;
    case 'event':
    case 'calendar':
      return Icons.event_note_outlined;
    case 'info':
    case 'notice':
      return Icons.info_outline_rounded;
    case 'groups':
    case 'users':
      return Icons.groups_outlined;
    default:
      return Icons.apps_rounded;
  }
}

String _formatShortDate(dynamic raw) {
  final s = (raw ?? '').toString().trim();
  if (s.isEmpty) return '';
  final dt = DateTime.tryParse(s)?.toLocal();
  if (dt == null) return s;
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec'
  ];
  final d = dt.day.toString().padLeft(2, '0');
  return '${months[dt.month - 1]} $d, ${dt.year}';
}

String stripMarkdownPlain(String raw) {
  var out = raw.trim();
  if (out.isEmpty) return '';
  out = out.replaceAllMapped(RegExp(r'!\[([^\]]*)\]\([^)]+\)'), (m) => m.group(1) ?? '');
  out = out.replaceAllMapped(RegExp(r'\[([^\]]+)\]\([^)]+\)'), (m) => m.group(1) ?? '');
  out = out.replaceAll(RegExp(r'```[a-zA-Z0-9_-]*\s*'), '');
  out = out.replaceAllMapped(
      RegExp(r'(^|\n)\s{0,3}(#{1,6}\s+|>\s+|[-*+]\s+|\d+\.\s+)'), (m) => m.group(1) ?? '');
  out = out.replaceAllMapped(RegExp(r'\*\*([^*]+)\*\*'), (m) => m.group(1) ?? '');
  out = out.replaceAllMapped(RegExp(r'__([^_]+)__'), (m) => m.group(1) ?? '');
  out = out.replaceAllMapped(RegExp(r'~~([^~]+)~~'), (m) => m.group(1) ?? '');
  out = out.replaceAllMapped(RegExp(r'`([^`]+)`'), (m) => m.group(1) ?? '');
  out = out.replaceAllMapped(RegExp(r'(^|[\s(])\*([^*\n]+)\*([\s.,;:!?)]|$)'), (m) => '${m.group(1)}${m.group(2)}${m.group(3)}');
  out = out.replaceAllMapped(RegExp(r'(^|[\s(])_([^_\n]+)_([\s.,;:!?)]|$)'), (m) => '${m.group(1)}${m.group(2)}${m.group(3)}');
  out = out.replaceAll('**', '').replaceAll('~~', '');
  out = out.replaceAll(RegExp(r'\s+'), ' ').trim();
  return out;
}

class PublicAnnouncementsScreen extends ConsumerStatefulWidget {
  final String? initialCategory;
  final String? initialDivision;
  final String? verifyToken;
  final String? unsubscribeToken;
  const PublicAnnouncementsScreen({
    super.key,
    this.initialCategory,
    this.initialDivision,
    this.verifyToken,
    this.unsubscribeToken,
  });

  @override
  ConsumerState<PublicAnnouncementsScreen> createState() =>
      _PublicAnnouncementsScreenState();
}

class _PublicAnnouncementsScreenState
    extends ConsumerState<PublicAnnouncementsScreen> {
  final _searchCtrl = TextEditingController();
  final _subEmailCtrl = TextEditingController();
  final _subNameCtrl = TextEditingController();
  final _subscribeSectionKey = GlobalKey();
  Timer? _searchDebounce;

  bool _loading = true;
  bool _subscribing = false;
  bool _archivesExpanded = false;
  bool _showNameField = false;
  bool _consentChecked = false;
  String? _subFeedback;
  bool _subSuccess = false;
  String? _unsubNotice;
  String? _verifyNotice;

  String _activeCategory = 'all';
  String _activeDivision = 'all';
  String _sortBy = 'most_recent';
  String? _activeMonth;
  int _page = 1;
  static const int _pageSize = 6;
  int _total = 0;

  List<Map<String, dynamic>> _items = [];
  List<Map<String, dynamic>> _featuredItems = [];
  List<Map<String, dynamic>> _archives = [];
  List<Map<String, dynamic>> _availableDivisions = [];
  List<Map<String, dynamic>> _availableCategories = [];
  Map<String, int> _categoryCounts = {};
  Map<String, int> _divisionCounts = {};
  Map<String, dynamic>? _livePageConfig;

  @override
  void initState() {
    super.initState();
    _activeCategory = _normalizeCategoryParam(widget.initialCategory);
    if ((widget.initialDivision ?? '').trim().isNotEmpty) {
      _activeDivision = widget.initialDivision!.trim().toLowerCase();
    }
    _fetchFeed();
    if ((widget.verifyToken ?? '').trim().isNotEmpty) {
      _processVerifySubscription(widget.verifyToken!.trim());
    }
    if ((widget.unsubscribeToken ?? '').trim().isNotEmpty) {
      _processUnsubscribe(widget.unsubscribeToken!.trim());
    }
  }

  @override
  void didUpdateWidget(covariant PublicAnnouncementsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    final nextCat = _normalizeCategoryParam(widget.initialCategory);
    final nextDiv = (widget.initialDivision ?? '').trim().isNotEmpty
        ? widget.initialDivision!.trim().toLowerCase()
        : 'all';
    if (nextCat != _activeCategory || nextDiv != _activeDivision) {
      setState(() {
        _activeCategory = nextCat;
        _activeDivision = nextDiv;
        _page = 1;
      });
      _fetchFeed();
    }
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchCtrl.dispose();
    _subEmailCtrl.dispose();
    _subNameCtrl.dispose();
    super.dispose();
  }

  Future<void> _processVerifySubscription(String token) async {
    try {
      final res = await MasterApiService().post(
        '/api/public/website/announcements/verify-subscription',
        {'token': token},
      );
      if (!mounted) return;
      final em = '${(res['data'] as Map?)?['email'] ?? ''}';
      setState(() {
        _verifyNotice = em.isNotEmpty
            ? 'Email verified! $em is now actively subscribed to SHAMIIT public announcements.'
            : 'Email verified! You are now actively subscribed to SHAMIIT public announcements.';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _verifyNotice =
            'Verification link could not be validated or has already been used.';
      });
    }
  }

  Future<void> _processUnsubscribe(String token) async {
    try {
      final res = await MasterApiService().post(
        '/api/public/website/announcements/unsubscribe',
        {'token': token},
      );
      if (!mounted) return;
      final em = '${(res['data'] as Map?)?['email'] ?? ''}';
      setState(() {
        _unsubNotice = em.isNotEmpty
            ? 'You ($em) have been unsubscribed from SHAMIIT public announcement alerts.'
            : 'You have been unsubscribed from SHAMIIT public announcement alerts.';
      });
    } catch (_) {}
  }

  Future<void> _fetchFeed() async {
    if (mounted) setState(() => _loading = true);
    try {
      final q = <String, String>{
        'sort': _sortBy,
        'page': '$_page',
        'page_size': '$_pageSize',
      };
      if (_activeCategory != 'all') q['category'] = _activeCategory;
      if (_activeDivision != 'all') q['division'] = _activeDivision;
      if (_searchCtrl.text.trim().isNotEmpty) {
        q['search'] = _searchCtrl.text.trim();
      }
      if ((_activeMonth ?? '').isNotEmpty) q['month'] = _activeMonth!;
      final uri = Uri(
        path: '/api/public/website/announcements',
        queryParameters: q,
      );
      final res = await MasterApiService().get(uri.toString());
      final rawData = res['data'];
      final data = rawData is Map
          ? Map<String, dynamic>.from(rawData)
          : <String, dynamic>{};
      if (!mounted) return;
      final rawCatsMap = data['category_counts'];
      final rawCounts = rawCatsMap is Map
          ? Map<String, dynamic>.from(rawCatsMap)
          : const <String, dynamic>{};
      final counts = <String, int>{};
      rawCounts.forEach((k, v) {
        final norm = _normalizeCategoryParam(k);
        final cnt = v is num ? v.toInt() : int.tryParse('$v') ?? 0;
        counts[norm] = (counts[norm] ?? 0) + cnt;
        counts[k.toLowerCase()] = cnt;
      });
      final rawDivsMap = data['division_counts'];
      final rawDivCounts = rawDivsMap is Map
          ? Map<String, dynamic>.from(rawDivsMap)
          : const <String, dynamic>{};
      final divCounts = <String, int>{};
      rawDivCounts.forEach((k, v) {
        divCounts[k.toLowerCase()] = (v as num?)?.toInt() ?? 0;
      });
      setState(() {
        _items = (data['items'] as List? ?? [])
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        _featuredItems = (data['featured_items'] as List? ?? [])
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        _archives = (data['archives'] as List? ?? [])
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        _availableDivisions = (data['available_divisions'] as List? ?? [])
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        _availableCategories = (data['available_categories'] as List? ?? [])
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        _total = (data['total'] as num?)?.toInt() ?? _items.length;
        _categoryCounts = counts;
        _divisionCounts = divCounts;
        if (data['page_config'] is Map) {
          _livePageConfig = Map<String, dynamic>.from(data['page_config']);
        }
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _selectCategory(String rawCode) {
    final code = _normalizeCategoryParam(rawCode);
    setState(() {
      _activeCategory = code;
      _page = 1;
    });
    final slug = _categoryRouteSlug(code);
    final divQ = _activeDivision != 'all' ? '?division=$_activeDivision' : '';
    final targetPath =
        slug.isEmpty ? '/announcements$divQ' : '/announcements/category/$slug$divQ';
    if (mounted && GoRouter.maybeOf(context) != null) {
      context.go(targetPath);
    }
    _fetchFeed();
  }

  Future<void> _subscribe() async {
    final site = ref.read(publicWebsiteProvider);
    final page = (_livePageConfig != null && _livePageConfig!.isNotEmpty)
        ? _livePageConfig!
        : site.page('announcements');
    final sec = page['sections_json'] is Map
        ? Map<String, dynamic>.from(page['sections_json'] as Map)
        : const <String, dynamic>{};
    final requireConsent = sec['require_subscription_consent'] != false;

    final email = _subEmailCtrl.text.trim();
    if (!email.contains('@') || !email.split('@').last.contains('.')) {
      setState(() {
        _subSuccess = false;
        _subFeedback = 'Please enter a valid email address.';
      });
      return;
    }
    if (requireConsent && !_consentChecked) {
      setState(() {
        _subSuccess = false;
        _subFeedback = 'Please accept the email updates consent checkbox first.';
      });
      return;
    }
    setState(() {
      _subscribing = true;
      _subFeedback = null;
    });
    try {
      final res = await MasterApiService().post(
        '/api/public/website/announcements/subscribe',
        {
          'email': email,
          if (_subNameCtrl.text.trim().isNotEmpty)
            'full_name': _subNameCtrl.text.trim(),
          'source_page': 'announcements',
          'subscription_scope': 'announcements',
          'consent_given': _consentChecked || !requireConsent,
        },
      );
      if (!mounted) return;
      final resData = res['data'] is Map
          ? Map<String, dynamic>.from(res['data'] as Map)
          : const <String, dynamic>{};
      final isPendingVer = '${resData['status'] ?? ''}' == 'pending_verification';
      setState(() {
        _subSuccess = true;
        _subFeedback = '${res['message'] ?? (isPendingVer ? 'Verification email sent! Check your inbox to confirm.' : 'Subscribed to SHAMIIT updates!')}';
        _subEmailCtrl.clear();
        _subNameCtrl.clear();
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _subSuccess = false;
        _subFeedback = e.toString().replaceFirst('Exception: ', '');
      });
    } finally {
      if (mounted) setState(() => _subscribing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final site = ref.watch(publicWebsiteProvider);
    final page = (_livePageConfig != null && _livePageConfig!.isNotEmpty)
        ? _livePageConfig!
        : site.page('announcements');
    final sec = page['sections_json'] is Map
        ? Map<String, dynamic>.from(page['sections_json'] as Map)
        : const <String, dynamic>{};

    final eyebrow = '${page['eyebrow'] ?? 'Public Announcements'}';
    final heroTitle = '${page['hero_title'] ?? 'Public'}';
    final heroHighlight = '${page['hero_highlight'] ?? 'Announcements'}';
    final heroSubtitle = '${page['hero_subtitle'] ?? 'Stay updated with the latest news, product launches, company updates, partnerships, events and important information from SHAMIIT.'}';
    final heroImg = '${page['hero_image_url'] ?? ''}'.trim();

    final latestTitle = '${sec['latest_section_title'] ?? 'Latest Announcements'}';
    final showSearch = sec['show_search'] != false;
    final showCategoryFilters = sec['show_category_filters'] != false;
    final showHighlights = sec['show_highlights_card'] != false;
    final showSubscribe = sec['show_subscribe_card'] != false;
    final showArchives = sec['show_archives_card'] != false;
    final readMoreLabel = '${sec['read_more_label'] ?? 'Read More'}';

    final baseTabs = (sec['category_tabs'] as List?)
            ?.whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList() ??
        const [
          {'code': 'all', 'label': 'All Announcements', 'icon': 'apps'},
          {
            'code': 'product_launches',
            'label': 'Product & Launches',
            'icon': 'rocket_launch'
          },
          {
            'code': 'company_updates',
            'label': 'Company Updates',
            'icon': 'campaign'
          },
          {
            'code': 'partnerships',
            'label': 'Partnerships',
            'icon': 'handshake'
          },
          {'code': 'events', 'label': 'Events', 'icon': 'event'},
          {
            'code': 'important_notices',
            'label': 'Important Notices',
            'icon': 'info'
          },
        ];
    final seenCodes = baseTabs
        .map((t) => _normalizeCategoryParam('${t['code'] ?? ''}'))
        .toSet();
    final rawTabs = <Map<String, dynamic>>[
      ...baseTabs,
      for (final dbCat in _availableCategories)
        if (!seenCodes.contains(_normalizeCategoryParam('${dbCat['code'] ?? ''}')) &&
            ((_categoryCounts[_normalizeCategoryParam('${dbCat['code'] ?? ''}')] ?? 0) > 0 ||
                const {
                  'awards',
                  'careers',
                  'press_releases',
                  'technology',
                  'product_updates',
                  'company_news',
                }.contains('${dbCat['code'] ?? ''}'.toLowerCase())))
          {
            'code': '${dbCat['code'] ?? ''}',
            'label': '${dbCat['label'] ?? dbCat['code'] ?? ''}',
            'icon': 'campaign',
          },
    ];

    final rawHighlights = (sec['highlights'] as List?)
            ?.whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList() ??
        const [
          {
            'icon': 'rocket_launch',
            'title': 'New Releases & Features',
            'subtitle': 'Latest product updates and enhancements',
            'category': 'product_launch',
          },
          {
            'icon': 'handshake',
            'title': 'Strategic Partnerships',
            'subtitle': 'Collaborations and ecosystem expansion',
            'category': 'partnership',
          },
          {
            'icon': 'groups',
            'title': 'Events & Webinars',
            'subtitle': 'Conferences, webinars and industry events',
            'category': 'event',
          },
        ];

    final w = MediaQuery.sizeOf(context).width;
    final isWide = w >= 1040;

    return ShamiitPublicScaffold(
      activeNav: 'about',
      pageKey: 'announcements',
      child: Column(
        children: [
          // =================================================================
          // HERO BANNER + FILTER PILL STRIP (Dark Indigo Cosmic Theme)
          // =================================================================
          Container(
            width: double.infinity,
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  Color(0xFF060818),
                  Color(0xFF100C33),
                  Color(0xFF1E1052),
                  Color(0xFF0A0D28),
                ],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
            ),
            child: Stack(
              children: [
                Positioned.fill(
                  child: IgnorePointer(
                    child: CustomPaint(painter: _HeroWaveMeshPainter()),
                  ),
                ),
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1320),
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(
                          isWide ? 40 : 18, 34, isWide ? 40 : 18, 34),
                      child: Column(
                        children: [
                          if (_unsubNotice != null) ...[
                            Container(
                              width: double.infinity,
                              margin: const EdgeInsets.only(bottom: 18),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 16, vertical: 12),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.1),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                    color: ShamiitPalette.cyan
                                        .withValues(alpha: 0.4)),
                              ),
                              child: Row(
                                children: [
                                  const Icon(Icons.check_circle_outline_rounded,
                                      color: ShamiitPalette.cyan, size: 18),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      _unsubNotice!,
                                      style: ShamiitPalette.sans(
                                          fontSize: 13, color: Colors.white),
                                    ),
                                  ),
                                  IconButton(
                                    onPressed: () =>
                                        setState(() => _unsubNotice = null),
                                    icon: const Icon(Icons.close_rounded,
                                        color: Colors.white70, size: 18),
                                  ),
                                ],
                              ),
                            ),
                          ],
                          LayoutBuilder(
                            builder: (_, cons) {
                              final split = cons.maxWidth >= 820;
                              final heroCopy = Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 13, vertical: 6),
                                    decoration: BoxDecoration(
                                      color: Colors.white.withValues(alpha: 0.08),
                                      borderRadius: BorderRadius.circular(99),
                                      border: Border.all(
                                          color: ShamiitPalette.violet
                                              .withValues(alpha: 0.45)),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        const Icon(Icons.campaign_outlined,
                                            size: 14,
                                            color: Color(0xFFC4B5FD)),
                                        const SizedBox(width: 7),
                                        Text(
                                          eyebrow,
                                          style: ShamiitPalette.sans(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600,
                                            color: const Color(0xFFE9D5FF),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(height: 16),
                                  Wrap(
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    children: [
                                      Text(
                                        '$heroTitle ',
                                        style: ShamiitPalette.serif(
                                          fontSize: isWide ? 48 : 34,
                                          color: Colors.white,
                                          height: 1.1,
                                        ),
                                      ),
                                      GradientText(
                                        heroHighlight,
                                        gradient: const LinearGradient(
                                          colors: [
                                            Color(0xFFA855F7),
                                            Color(0xFF7C3AED),
                                            Color(0xFF22D3EE),
                                          ],
                                        ),
                                        style: ShamiitPalette.serif(
                                          fontSize: isWide ? 48 : 34,
                                          color: Colors.white,
                                          height: 1.1,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 14),
                                  ConstrainedBox(
                                    constraints:
                                        const BoxConstraints(maxWidth: 560),
                                    child: Text(
                                      heroSubtitle,
                                      style: ShamiitPalette.sans(
                                        fontSize: isWide ? 15.2 : 13.8,
                                        color:
                                            Colors.white.withValues(alpha: 0.8),
                                        height: 1.6,
                                      ),
                                    ),
                                  ),
                                ],
                              );

                              final heroArt = _AnnouncementsHeroGraphic(
                                customImageUrl: heroImg,
                                compact: !split,
                              );

                              if (split) {
                                return Row(
                                  crossAxisAlignment: CrossAxisAlignment.center,
                                  children: [
                                    Expanded(flex: 6, child: heroCopy),
                                    const SizedBox(width: 28),
                                    Expanded(flex: 5, child: heroArt),
                                  ],
                                );
                              }
                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  heroCopy,
                                  const SizedBox(height: 22),
                                  heroArt,
                                ],
                              );
                            },
                          ),
                          if (showCategoryFilters) ...[
                            const SizedBox(height: 26),
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 10),
                              decoration: BoxDecoration(
                                color: const Color(0xFF0A0E24)
                                    .withValues(alpha: 0.88),
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(
                                    color: ShamiitPalette.violet
                                        .withValues(alpha: 0.32)),
                                boxShadow: [
                                  BoxShadow(
                                    color: ShamiitPalette.violet
                                        .withValues(alpha: 0.14),
                                    blurRadius: 24,
                                    offset: const Offset(0, 8),
                                  ),
                                ],
                              ),
                              child: Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                alignment: WrapAlignment.spaceBetween,
                                children: rawTabs.map((t) {
                                  final code = _normalizeCategoryParam('${t['code'] ?? 'all'}');
                                  final lbl = '${t['label'] ?? code}';
                                  final ic = _iconFromName('${t['icon']}');
                                  final selected = _activeCategory == code;
                                  final cnt = code == 'all'
                                      ? _categoryCounts.values
                                          .fold<int>(0, (a, b) => a + b)
                                      : (_categoryCounts[code] ?? 0);
                                  return InkWell(
                                    borderRadius: BorderRadius.circular(11),
                                    onTap: () => _selectCategory(code),
                                    child: AnimatedContainer(
                                      duration:
                                          const Duration(milliseconds: 160),
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 15, vertical: 10),
                                      decoration: BoxDecoration(
                                        gradient: selected
                                            ? const LinearGradient(
                                                colors: [
                                                  Color(0xFF6D28D9),
                                                  Color(0xFF8B5CF6),
                                                ],
                                              )
                                            : null,
                                        color: selected
                                            ? null
                                            : Colors.white
                                                .withValues(alpha: 0.03),
                                        borderRadius: BorderRadius.circular(11),
                                        border: Border.all(
                                          color: selected
                                              ? const Color(0xFFA78BFA)
                                              : Colors.white
                                                  .withValues(alpha: 0.08),
                                        ),
                                        boxShadow: selected
                                            ? [
                                                BoxShadow(
                                                  color: ShamiitPalette.violet
                                                      .withValues(alpha: 0.4),
                                                  blurRadius: 14,
                                                )
                                              ]
                                            : null,
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(ic,
                                              size: 16,
                                              color: selected
                                                  ? Colors.white
                                                  : const Color(0xFFC4B5FD)),
                                          const SizedBox(width: 8),
                                          Text(
                                            cnt > 0 ? '$lbl ($cnt)' : lbl,
                                            style: ShamiitPalette.sans(
                                              fontSize: 12.8,
                                              fontWeight: selected
                                                  ? FontWeight.w700
                                                  : FontWeight.w500,
                                              color: selected
                                                  ? Colors.white
                                                  : Colors.white
                                                      .withValues(alpha: 0.88),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  );
                                }).toList(),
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
          ),

          // =================================================================
          // MAIN LIGHT CONTAINER (Left: Announcements List | Right: Sidebar)
          // =================================================================
          Container(
            width: double.infinity,
            color: const Color(0xFFEEF0FA),
            padding: EdgeInsets.symmetric(
                horizontal: isWide ? 40 : 14, vertical: isWide ? 36 : 22),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1320),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_verifyNotice != null) ...[
                      Container(
                        margin: const EdgeInsets.only(bottom: 16),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 12),
                        decoration: BoxDecoration(
                          color: const Color(0xFFECFDF5),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: const Color(0xFF6EE7B7)),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.verified_outlined,
                                color: Color(0xFF059669), size: 20),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                _verifyNotice!,
                                style: ShamiitPalette.sans(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: const Color(0xFF065F46)),
                              ),
                            ),
                            IconButton(
                              icon: const Icon(Icons.close_rounded, size: 16),
                              onPressed: () =>
                                  setState(() => _verifyNotice = null),
                            ),
                          ],
                        ),
                      ),
                    ],
                    if (_unsubNotice != null) ...[
                      Container(
                        margin: const EdgeInsets.only(bottom: 16),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 12),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFFFBEB),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: const Color(0xFFFCD34D)),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.unsubscribe_outlined,
                                color: Color(0xFFB45309), size: 20),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                _unsubNotice!,
                                style: ShamiitPalette.sans(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: const Color(0xFF78350F)),
                              ),
                            ),
                            IconButton(
                              icon: const Icon(Icons.close_rounded, size: 16),
                              onPressed: () =>
                                  setState(() => _unsubNotice = null),
                            ),
                          ],
                        ),
                      ),
                    ],
                    LayoutBuilder(
                      builder: (_, cons) {
                        final desktop = cons.maxWidth >= 960;
                        final mainList = _buildAnnouncementsMainCard(
                          latestTitle: latestTitle,
                          showSearch: showSearch,
                          readMoreLabel: readMoreLabel,
                          sec: sec,
                          isNarrow: cons.maxWidth < 680,
                        );
                        final sideCol = _buildSidebarColumn(
                          showHighlights: showHighlights,
                          showSubscribe: showSubscribe,
                          showArchives: showArchives,
                          highlights: rawHighlights,
                          sec: sec,
                        );
                        if (desktop) {
                          return Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(child: mainList),
                              const SizedBox(width: 24),
                              SizedBox(width: 340, child: sideCol),
                            ],
                          );
                        }
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            mainList,
                            const SizedBox(height: 20),
                            sideCol,
                          ],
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

  Widget _buildAnnouncementsMainCard({
    required String latestTitle,
    required bool showSearch,
    required String readMoreLabel,
    required Map<String, dynamic> sec,
    required bool isNarrow,
  }) {
    final emptyTitle = '${sec['empty_state_title'] ?? 'No Public Announcements Published Yet'}';
    final emptySub = '${sec['empty_state_subtitle'] ?? 'Subscribe to receive email updates when new SHAMIIT announcements go live.'}';

    return Container(
      padding: EdgeInsets.all(isNarrow ? 16 : 26),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFFE2E6F3)),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF1E1B4B).withValues(alpha: 0.05),
            blurRadius: 24,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 12,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              ConstrainedBox(
                constraints: BoxConstraints(
                    maxWidth: isNarrow ? 300 : 520),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        latestTitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: ShamiitPalette.serif(
                          fontSize: isNarrow ? 20 : 27,
                          color: const Color(0xFF111827),
                        ),
                      ),
                    ),
                    if (_total > 0) ...[
                      const SizedBox(width: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 9, vertical: 3),
                        decoration: BoxDecoration(
                          color: const Color(0xFFEDE9FE),
                          borderRadius: BorderRadius.circular(99),
                        ),
                        child: Text(
                          '$_total',
                          style: ShamiitPalette.sans(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: const Color(0xFF6D28D9),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (showSearch)
                    SizedBox(
                      width: isNarrow ? 210 : 225,
                      height: 38,
                      child: TextField(
                        controller: _searchCtrl,
                        onChanged: (_) {
                          _searchDebounce?.cancel();
                          _searchDebounce = Timer(
                            const Duration(milliseconds: 300),
                            () {
                              _page = 1;
                              _fetchFeed();
                            },
                          );
                        },
                        style: ShamiitPalette.sans(
                            fontSize: 12.8, color: ShamiitPalette.ink),
                        decoration: InputDecoration(
                          hintText: 'Search announcements...',
                          hintStyle: ShamiitPalette.sans(
                              fontSize: 12.2, color: const Color(0xFF94A3B8)),
                          prefixIcon: const Icon(Icons.search_rounded,
                              size: 16, color: Color(0xFF64748B)),
                          suffixIcon: _searchCtrl.text.isNotEmpty
                              ? IconButton(
                                  icon: const Icon(Icons.close_rounded,
                                      size: 14),
                                  onPressed: () {
                                    _searchCtrl.clear();
                                    _page = 1;
                                    _fetchFeed();
                                  },
                                )
                              : null,
                          filled: true,
                          fillColor: const Color(0xFFF8FAFC),
                          contentPadding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 0),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                            borderSide:
                                const BorderSide(color: Color(0xFFE2E8F0)),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                            borderSide:
                                const BorderSide(color: Color(0xFFE2E8F0)),
                          ),
                        ),
                      ),
                    ),
                  Container(
                    height: 38,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: DropdownButtonHideUnderline(
                      child: DropdownButton<String>(
                        value: _sortBy,
                        icon: const Icon(Icons.keyboard_arrow_down_rounded,
                            size: 18, color: Color(0xFF475569)),
                        style: ShamiitPalette.sans(
                            fontSize: 12.8,
                            fontWeight: FontWeight.w600,
                            color: ShamiitPalette.ink),
                        items: const [
                          DropdownMenuItem(
                              value: 'most_recent',
                              child: Text('Sort by: Most Recent')),
                          DropdownMenuItem(
                              value: 'oldest',
                              child: Text('Sort by: Oldest First')),
                          DropdownMenuItem(
                              value: 'priority',
                              child: Text('Sort by: Priority')),
                        ],
                        onChanged: (v) {
                          if (v == null) return;
                          setState(() {
                            _sortBy = v;
                            _page = 1;
                          });
                          _fetchFeed();
                        },
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
          if (_activeMonth != null ||
              _activeCategory != 'all' ||
              _activeDivision != 'all' ||
              _searchCtrl.text.trim().isNotEmpty) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (_activeMonth != null)
                  Chip(
                    label: Text('Archive: $_activeMonth',
                        style: ShamiitPalette.sans(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: const Color(0xFF5B21B6))),
                    backgroundColor: const Color(0xFFEDE9FE),
                    deleteIcon: const Icon(Icons.close_rounded, size: 15),
                    onDeleted: () {
                      setState(() {
                        _activeMonth = null;
                        _page = 1;
                      });
                      _fetchFeed();
                    },
                  ),
                if (_activeCategory != 'all')
                  Chip(
                    label: Text(
                        'Category: ${_kCatMeta[_activeCategory]?.label ?? _activeCategory}',
                        style: ShamiitPalette.sans(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: const Color(0xFF5B21B6))),
                    backgroundColor: const Color(0xFFEDE9FE),
                    deleteIcon: const Icon(Icons.close_rounded, size: 15),
                    onDeleted: () => _selectCategory('all'),
                  ),
                if (_activeDivision != 'all')
                  Chip(
                    label: Text(
                        'Division: ${_kDefaultDivisionLabels[_activeDivision] ?? _activeDivision}',
                        style: ShamiitPalette.sans(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: const Color(0xFF0369A1))),
                    backgroundColor: const Color(0xFFE0F2FE),
                    deleteIcon: const Icon(Icons.close_rounded, size: 15),
                    onDeleted: () {
                      setState(() {
                        _activeDivision = 'all';
                        _page = 1;
                      });
                      _fetchFeed();
                    },
                  ),
              ],
            ),
          ],
          if ((sec['show_division_filter'] != false) &&
              _availableDivisions.isNotEmpty) ...[
            const SizedBox(height: 14),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: const Text('All SHAMIIT Products',
                          style: TextStyle(fontSize: 11.5)),
                      selected: _activeDivision == 'all',
                      onSelected: (_) {
                        setState(() {
                          _activeDivision = 'all';
                          _page = 1;
                        });
                        _fetchFeed();
                      },
                    ),
                  ),
                  ..._availableDivisions.map((d) {
                    final code = '${d['code'] ?? ''}'.toLowerCase();
                    final label = '${d['label'] ?? code}';
                    final cnt = _divisionCounts[code] ?? 0;
                    return Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        label: Text(
                          cnt > 0 ? '$label ($cnt)' : label,
                          style: const TextStyle(fontSize: 11.5),
                        ),
                        selected: _activeDivision == code,
                        onSelected: (_) {
                          setState(() {
                            _activeDivision =
                                _activeDivision == code ? 'all' : code;
                            _page = 1;
                          });
                          _fetchFeed();
                        },
                      ),
                    );
                  }),
                ],
              ),
            ),
          ],
          if ((sec['show_featured_section'] != false) &&
              _featuredItems.isNotEmpty &&
              _activeCategory == 'all' &&
              _activeDivision == 'all' &&
              _searchCtrl.text.trim().isEmpty) ...[
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFFF5F3FF), Color(0xFFEFF6FF)],
                ),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                    color: const Color(0xFF7C3AED).withValues(alpha: 0.22)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.auto_awesome_rounded,
                          size: 16, color: Color(0xFF6D28D9)),
                      const SizedBox(width: 6),
                      Text(
                        '${sec['featured_section_title'] ?? 'Featured Announcements'}',
                        style: ShamiitPalette.sans(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w800,
                          color: const Color(0xFF4C1D95),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: _featuredItems.take(3).map((f) {
                      final slug = '${f['slug'] ?? f['id'] ?? ''}';
                      return InkWell(
                        borderRadius: BorderRadius.circular(11),
                        onTap: () => context.go('/announcements/$slug'),
                        child: Container(
                          width: isNarrow ? double.infinity : 260,
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(11),
                            border:
                                Border.all(color: const Color(0xFFDDD6FE)),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${f['title'] ?? ''}',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: ShamiitPalette.sans(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: ShamiitPalette.ink,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                _formatShortDate(
                                    f['published_at'] ?? f['created_at']),
                                style: ShamiitPalette.sans(
                                  fontSize: 11,
                                  color: const Color(0xFF6D28D9),
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 20),
          if (_loading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 64),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_items.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 46),
              decoration: BoxDecoration(
                color: const Color(0xFFF8F9FE),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Column(
                children: [
                  Container(
                    width: 60,
                    height: 60,
                    decoration: BoxDecoration(
                      color: const Color(0xFFEDE9FE),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: const Icon(Icons.campaign_outlined,
                        color: Color(0xFF6D28D9), size: 30),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    emptyTitle,
                    textAlign: TextAlign.center,
                    style: ShamiitPalette.sans(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      color: ShamiitPalette.ink,
                    ),
                  ),
                  const SizedBox(height: 6),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 440),
                    child: Text(
                      emptySub,
                      textAlign: TextAlign.center,
                      style: ShamiitPalette.sans(
                          fontSize: 13.5,
                          color: ShamiitPalette.inkMuted,
                          height: 1.5),
                    ),
                  ),
                  if (_activeCategory != 'all' ||
                      _activeDivision != 'all' ||
                      _activeMonth != null ||
                      _searchCtrl.text.trim().isNotEmpty) ...[
                    const SizedBox(height: 16),
                    OutlinedButton.icon(
                      onPressed: () {
                        _searchCtrl.clear();
                        setState(() {
                          _activeCategory = 'all';
                          _activeDivision = 'all';
                          _activeMonth = null;
                          _sortBy = 'most_recent';
                          _page = 1;
                        });
                        _fetchFeed();
                      },
                      icon: const Icon(Icons.refresh_rounded, size: 16),
                      label: const Text('Show All Announcements'),
                    ),
                  ],
                ],
              ),
            )
          else
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: _items.length,
              separatorBuilder: (_, __) => const SizedBox(height: 14),
              itemBuilder: (_, idx) {
                final item = _items[idx];
                return _AnnouncementListCard(
                  item: item,
                  readMoreLabel: readMoreLabel,
                  isNarrow: isNarrow,
                  onOpen: () {
                    final slug = '${item['slug'] ?? item['id'] ?? ''}';
                    context.go('/announcements/$slug');
                  },
                );
              },
            ),
          if (_total > _pageSize) ...[
            const SizedBox(height: 22),
            AppPaginationBar(
              currentPage: _page,
              totalItems: _total,
              pageSize: _pageSize,
              currentItemCount: _items.length,
              pageSizes: const [6, 12, 24],
              itemLabel: 'announcements',
              showContainer: false,
              onPageChanged: (p) {
                setState(() => _page = p);
                _fetchFeed();
              },
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildSidebarColumn({
    required bool showHighlights,
    required bool showSubscribe,
    required bool showArchives,
    required List<Map<String, dynamic>> highlights,
    required Map<String, dynamic> sec,
  }) {
    final hlTitle = '${sec['highlights_title'] ?? 'Announcement Highlights'}';
    final subTitle = '${sec['subscribe_title'] ?? 'Get Announcement Updates'}';
    final subSubtitle = '${sec['subscribe_subtitle'] ?? 'Subscribe to receive important news, product releases and event updates from SHAMIIT.'}';
    final subPlaceholder = '${sec['subscribe_placeholder'] ?? 'Enter your email address'}';
    final subBtnLabel = '${sec['subscribe_button_label'] ?? 'Subscribe'}';
    final archTitle = '${sec['archives_title'] ?? 'Announcement Archives'}';
    final archSubtitle = '${sec['archives_subtitle'] ?? 'Browse older announcements by month and year.'}';
    final archCta = '${sec['archives_cta_label'] ?? 'View Archives'}';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showHighlights) ...[
          Container(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: const Color(0xFFE2E6F3)),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF1E1B4B).withValues(alpha: 0.05),
                  blurRadius: 18,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      colors: [Color(0xFF6D28D9), Color(0xFF7C3AED)],
                    ),
                    borderRadius:
                        BorderRadius.vertical(top: Radius.circular(17)),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.star_outline_rounded,
                          color: Colors.white, size: 19),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Text(
                          hlTitle,
                          style: ShamiitPalette.sans(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    children: highlights.asMap().entries.map((entry) {
                      final i = entry.key;
                      final h = entry.value;
                      final cat = '${h['category'] ?? ''}'.trim().toLowerCase();
                      return Column(
                        children: [
                          if (i > 0)
                            const Divider(height: 16, color: Color(0xFFF1F5F9)),
                          InkWell(
                            borderRadius: BorderRadius.circular(10),
                            onTap: cat.isEmpty
                                ? null
                                : () => _selectCategory(cat),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 4, vertical: 6),
                              child: Row(
                                children: [
                                  Container(
                                    width: 36,
                                    height: 36,
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFF5F3FF),
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: Icon(
                                      _iconFromName('${h['icon']}'),
                                      size: 18,
                                      color: const Color(0xFF6D28D9),
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          '${h['title'] ?? ''}',
                                          style: ShamiitPalette.sans(
                                            fontSize: 13.5,
                                            fontWeight: FontWeight.w700,
                                            color: ShamiitPalette.ink,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          '${h['subtitle'] ?? ''}',
                                          style: ShamiitPalette.sans(
                                            fontSize: 11.8,
                                            color: ShamiitPalette.inkMuted,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      );
                    }).toList(),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
        ],
        if (showSubscribe) ...[
          Container(
            key: _subscribeSectionKey,
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [
                  Color(0xFF4C1D95),
                  Color(0xFF6D28D9),
                  Color(0xFF7C3AED),
                ],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                  color: const Color(0xFFA78BFA).withValues(alpha: 0.4)),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF6D28D9).withValues(alpha: 0.28),
                  blurRadius: 24,
                  offset: const Offset(0, 10),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(Icons.mail_outline_rounded,
                          color: Colors.white, size: 19),
                    ),
                    const SizedBox(width: 11),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            subTitle,
                            style: ShamiitPalette.sans(
                              fontSize: 16.2,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            subSubtitle,
                            style: ShamiitPalette.sans(
                              fontSize: 12.2,
                              color: Colors.white.withValues(alpha: 0.86),
                              height: 1.45,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 15),
                if (_showNameField) ...[
                  TextField(
                    controller: _subNameCtrl,
                    style: ShamiitPalette.sans(
                        fontSize: 13.2, color: ShamiitPalette.ink),
                    decoration: InputDecoration(
                      hintText: 'Your full name (optional)',
                      hintStyle: ShamiitPalette.sans(
                          fontSize: 12.5, color: const Color(0xFF94A3B8)),
                      prefixIcon: const Icon(Icons.person_outline_rounded,
                          size: 17, color: Color(0xFF64748B)),
                      filled: true,
                      fillColor: Colors.white,
                      contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 12),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(11),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                  const SizedBox(height: 9),
                ],
                TextField(
                  controller: _subEmailCtrl,
                  keyboardType: TextInputType.emailAddress,
                  onSubmitted: (_) => _subscribe(),
                  style: ShamiitPalette.sans(
                      fontSize: 13.2, color: ShamiitPalette.ink),
                  decoration: InputDecoration(
                    hintText: subPlaceholder,
                    hintStyle: ShamiitPalette.sans(
                        fontSize: 12.5, color: const Color(0xFF94A3B8)),
                    prefixIcon: const Icon(Icons.mail_outline_rounded,
                        size: 17, color: Color(0xFF64748B)),
                    filled: true,
                    fillColor: Colors.white,
                    contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 12),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(11),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                if (sec['require_subscription_consent'] != false) ...[
                  InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () =>
                        setState(() => _consentChecked = !_consentChecked),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: 22,
                          height: 22,
                          child: Checkbox(
                            value: _consentChecked,
                            onChanged: (v) =>
                                setState(() => _consentChecked = v ?? false),
                            side: const BorderSide(color: Colors.white70),
                            activeColor: const Color(0xFF22D3EE),
                            checkColor: const Color(0xFF1E1B4B),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '${sec['consent_label'] ?? 'I agree to receive official SHAMIIT announcement emails and accept the Privacy Policy.'}',
                            style: ShamiitPalette.sans(
                              fontSize: 11.2,
                              color: Colors.white.withValues(alpha: 0.9),
                              height: 1.35,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
                InkWell(
                  borderRadius: BorderRadius.circular(11),
                  onTap: _subscribing ? null : _subscribe,
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFF8B5CF6), Color(0xFF22D3EE)],
                      ),
                      borderRadius: BorderRadius.circular(11),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.18),
                          blurRadius: 12,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Center(
                      child: _subscribing
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                  strokeWidth: 2, color: Colors.white),
                            )
                          : Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  subBtnLabel,
                                  style: ShamiitPalette.sans(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w800,
                                    color: Colors.white,
                                  ),
                                ),
                                const SizedBox(width: 7),
                                const Icon(Icons.arrow_forward_rounded,
                                    color: Colors.white, size: 17),
                              ],
                            ),
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Align(
                  alignment: Alignment.centerRight,
                  child: InkWell(
                    onTap: () =>
                        setState(() => _showNameField = !_showNameField),
                    child: Text(
                      _showNameField ? 'Hide name field' : '+ Add your name',
                      style: ShamiitPalette.sans(
                        fontSize: 11.2,
                        color: Colors.white.withValues(alpha: 0.8),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
                if (_subFeedback != null) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 11, vertical: 9),
                    decoration: BoxDecoration(
                      color: _subSuccess
                          ? const Color(0xFF10B981).withValues(alpha: 0.2)
                          : const Color(0xFFEF4444).withValues(alpha: 0.22),
                      borderRadius: BorderRadius.circular(9),
                      border: Border.all(
                        color: _subSuccess
                            ? const Color(0xFF34D399)
                            : const Color(0xFFFCA5A5),
                      ),
                    ),
                    child: Text(
                      _subFeedback!,
                      style: ShamiitPalette.sans(
                        fontSize: 12,
                        color: Colors.white,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 18),
        ],
        if (showArchives)
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: const Color(0xFFE2E6F3)),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF1E1B4B).withValues(alpha: 0.05),
                  blurRadius: 18,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(7),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF5F3FF),
                        borderRadius: BorderRadius.circular(9),
                      ),
                      child: const Icon(Icons.inventory_2_outlined,
                          size: 18, color: Color(0xFF4F46E5)),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        archTitle,
                        style: ShamiitPalette.sans(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w800,
                          color: ShamiitPalette.ink,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  archSubtitle,
                  style: ShamiitPalette.sans(
                    fontSize: 12.6,
                    color: ShamiitPalette.inkMuted,
                    height: 1.45,
                  ),
                ),
                const SizedBox(height: 12),
                InkWell(
                  onTap: () =>
                      setState(() => _archivesExpanded = !_archivesExpanded),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        _archivesExpanded ? 'Hide Archives' : archCta,
                        style: ShamiitPalette.sans(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w800,
                          color: const Color(0xFF6D28D9),
                        ),
                      ),
                      const SizedBox(width: 5),
                      Icon(
                        _archivesExpanded
                            ? Icons.keyboard_arrow_up_rounded
                            : Icons.arrow_forward_rounded,
                        size: 17,
                        color: const Color(0xFF6D28D9),
                      ),
                    ],
                  ),
                ),
                if (_archivesExpanded) ...[
                  const Divider(height: 22),
                  if (_archives.isEmpty)
                    Text(
                      'No archived months available yet.',
                      style: ShamiitPalette.sans(
                          fontSize: 12.2, color: ShamiitPalette.inkMuted),
                    )
                  else
                    ..._archives.map((a) {
                      final mKey = '${a['month_key'] ?? ''}';
                      final mLabel = '${a['month_label'] ?? mKey}';
                      final cnt = (a['count'] as num?)?.toInt() ?? 0;
                      final sel = _activeMonth == mKey;
                      return InkWell(
                        onTap: () {
                          setState(() {
                            _activeMonth = sel ? null : mKey;
                            _page = 1;
                          });
                          _fetchFeed();
                        },
                        borderRadius: BorderRadius.circular(8),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 7),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                mLabel,
                                style: ShamiitPalette.sans(
                                  fontSize: 12.8,
                                  fontWeight:
                                      sel ? FontWeight.w800 : FontWeight.w600,
                                  color: sel
                                      ? const Color(0xFF6D28D9)
                                      : ShamiitPalette.ink,
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 2),
                                decoration: BoxDecoration(
                                  color: sel
                                      ? const Color(0xFF6D28D9)
                                      : const Color(0xFFF1F5F9),
                                  borderRadius: BorderRadius.circular(99),
                                ),
                                child: Text(
                                  '$cnt',
                                  style: ShamiitPalette.sans(
                                    fontSize: 11.2,
                                    fontWeight: FontWeight.w700,
                                    color: sel
                                        ? Colors.white
                                        : ShamiitPalette.inkMuted,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    }),
                ],
              ],
            ),
          ),
      ],
    );
  }
}

class _AnnouncementListCard extends StatefulWidget {
  final Map<String, dynamic> item;
  final String readMoreLabel;
  final bool isNarrow;
  final VoidCallback onOpen;
  const _AnnouncementListCard({
    required this.item,
    required this.readMoreLabel,
    required this.isNarrow,
    required this.onOpen,
  });

  @override
  State<_AnnouncementListCard> createState() => _AnnouncementListCardState();
}

class _AnnouncementListCardState extends State<_AnnouncementListCard> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final catKey = '${item['category'] ?? 'company_update'}'.toLowerCase();
    final meta = _kCatMeta[catKey] ??
        (
          label: catKey.replaceAll('_', ' ').toUpperCase(),
          icon: Icons.campaign_outlined,
          accent: const Color(0xFF4F46E5),
        );
    final dateStr =
        _formatShortDate(item['published_at'] ?? item['created_at']);
    final isPinned = item['is_pinned'] == true;
    final coverUrl = '${item['cover_image_url'] ?? ''}'.trim();

    final thumb = _AnnouncementCategoryThumbnail(
      categoryKey: catKey,
      coverImageUrl: coverUrl,
      width: widget.isNarrow ? double.infinity : 172,
      height: widget.isNarrow ? 132 : 104,
    );

    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: meta.accent.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(99),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(meta.icon, size: 12.5, color: meta.accent),
                  const SizedBox(width: 5),
                  Text(
                    meta.label,
                    style: ShamiitPalette.sans(
                      fontSize: 11.4,
                      fontWeight: FontWeight.w700,
                      color: meta.accent,
                    ),
                  ),
                ],
              ),
            ),
            if (dateStr.isNotEmpty)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.event_note_outlined,
                      size: 13.5, color: Color(0xFF64748B)),
                  const SizedBox(width: 4),
                  Text(
                    dateStr,
                    style: ShamiitPalette.sans(
                      fontSize: 12.2,
                      fontWeight: FontWeight.w500,
                      color: ShamiitPalette.inkMuted,
                    ),
                  ),
                ],
              ),
            if (item['is_featured'] == true)
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: const Color(0xFFEDE9FE),
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  'FEATURED',
                  style: ShamiitPalette.sans(
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    color: const Color(0xFF6D28D9),
                  ),
                ),
              ),
            if (isPinned)
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: const Color(0xFFFEF3C7),
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  'PINNED',
                  style: ShamiitPalette.sans(
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    color: const Color(0xFFB45309),
                  ),
                ),
              ),
            ...(item['division_tags'] as List? ?? const [])
                .take(2)
                .map((dv) => Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 7, vertical: 3),
                      decoration: BoxDecoration(
                        color: const Color(0xFFE0F2FE),
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: Text(
                        _kDefaultDivisionLabels['$dv'.toLowerCase()] ??
                            '$dv'.toUpperCase(),
                        style: ShamiitPalette.sans(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFF0369A1),
                        ),
                      ),
                    )),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          '${item['title'] ?? ''}',
          style: ShamiitPalette.sans(
            fontSize: 16.5,
            fontWeight: FontWeight.w800,
            color: const Color(0xFF0F172A),
            height: 1.32,
          ),
        ),
        const SizedBox(height: 5),
        Text(
          stripMarkdownPlain('${item['summary'] ?? item['body'] ?? ''}'),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: ShamiitPalette.sans(
            fontSize: 13.2,
            color: ShamiitPalette.inkMuted,
            height: 1.5,
          ),
        ),
      ],
    );

    final ctaBtn = OutlinedButton(
      onPressed: widget.onOpen,
      style: OutlinedButton.styleFrom(
        side: const BorderSide(color: Color(0xFFC4B5FD)),
        foregroundColor: const Color(0xFF5B21B6),
        padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 10),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(99)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            widget.readMoreLabel,
            style: ShamiitPalette.sans(
                fontSize: 12.6,
                fontWeight: FontWeight.w700,
                color: const Color(0xFF5B21B6)),
          ),
          const SizedBox(width: 5),
          const Icon(Icons.arrow_forward_rounded, size: 14),
        ],
      ),
    );

    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: InkWell(
        onTap: widget.onOpen,
        borderRadius: BorderRadius.circular(16),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: _hover
                  ? const Color(0xFFA78BFA)
                  : const Color(0xFFE5E9F5),
            ),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF4F46E5)
                    .withValues(alpha: _hover ? 0.1 : 0.03),
                blurRadius: _hover ? 20 : 10,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: widget.isNarrow
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    thumb,
                    const SizedBox(height: 12),
                    body,
                    const SizedBox(height: 12),
                    ctaBtn,
                  ],
                )
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    thumb,
                    const SizedBox(width: 16),
                    Expanded(child: body),
                    const SizedBox(width: 14),
                    ctaBtn,
                  ],
                ),
        ),
      ),
    );
  }
}

class _AnnouncementCategoryThumbnail extends StatelessWidget {
  final String categoryKey;
  final String coverImageUrl;
  final double width;
  final double height;

  const _AnnouncementCategoryThumbnail({
    required this.categoryKey,
    required this.coverImageUrl,
    required this.width,
    required this.height,
  });

  @override
  Widget build(BuildContext context) {
    Widget fallbackGraphic() {
      if (categoryKey == 'important_notice') {
        return Image.asset(
          'assets/images/ann_thumb_notice_3d.jpg',
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => CustomPaint(
            painter: _CategoryThumbPainter(categoryKey),
            child: const SizedBox.expand(),
          ),
        );
      }
      return CustomPaint(
        painter: _CategoryThumbPainter(categoryKey),
        child: const SizedBox.expand(),
      );
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: SizedBox(
        width: width,
        height: height,
        child: coverImageUrl.isNotEmpty
            ? (coverImageUrl.startsWith('assets/')
                ? Image.asset(
                    coverImageUrl,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => fallbackGraphic(),
                  )
                : Image.network(
                    coverImageUrl,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => fallbackGraphic(),
                  ))
            : fallbackGraphic(),
      ),
    );
  }
}

class _AnnouncementsHeroGraphic extends StatelessWidget {
  final String customImageUrl;
  final bool compact;
  const _AnnouncementsHeroGraphic({
    required this.customImageUrl,
    required this.compact,
  });

  @override
  Widget build(BuildContext context) {
    final h = compact ? 185.0 : 230.0;
    final vectorHero = SizedBox(
      height: h,
      width: double.infinity,
      child: CustomPaint(
        painter: _MegaphoneHero3DPainter(),
        child: const SizedBox.expand(),
      ),
    );

    final url = customImageUrl.trim();
    final effectiveUrl =
        url.isEmpty ? 'assets/images/announcements_hero_3d.jpg' : url;
    return Container(
      height: h,
      width: double.infinity,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: const Color(0xFF7C3AED).withValues(alpha: 0.35),
        ),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF22D3EE).withValues(alpha: 0.16),
            blurRadius: 34,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(19),
        child: effectiveUrl.startsWith('assets/')
            ? Image.asset(
                effectiveUrl,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => vectorHero,
              )
            : Image.network(
                effectiveUrl,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => vectorHero,
              ),
      ),
    );
  }
}

class _HeroWaveMeshPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final p1 = Paint()
      ..color = const Color(0xFF8B5CF6).withValues(alpha: 0.14)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.1;
    final p2 = Paint()
      ..color = const Color(0xFF22D3EE).withValues(alpha: 0.11)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;

    for (var i = 0; i < 6; i++) {
      final dy = size.height * (0.48 + i * 0.08);
      final path = Path()..moveTo(0, dy);
      path.cubicTo(
        size.width * 0.25,
        dy - 48 + i * 6,
        size.width * 0.68,
        dy + 42 - i * 4,
        size.width,
        dy - 18,
      );
      canvas.drawPath(path, i.isEven ? p1 : p2);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _MegaphoneHero3DPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width * 0.56;
    final cy = size.height * 0.48;

    // Glowing radial nebula
    final aura = Paint()
      ..shader = RadialGradient(
        colors: [
          const Color(0xFF8B5CF6).withValues(alpha: 0.42),
          const Color(0xFF06B6D4).withValues(alpha: 0.15),
          Colors.transparent,
        ],
      ).createShader(Rect.fromCircle(center: Offset(cx, cy), radius: size.height * 0.62));
    canvas.drawCircle(Offset(cx, cy), size.height * 0.62, aura);

    // Glowing base holographic ring
    final ringRect = Rect.fromCenter(
      center: Offset(cx, size.height * 0.80),
      width: size.height * 0.78,
      height: size.height * 0.20,
    );
    canvas.drawOval(
      ringRect,
      Paint()
        ..shader = const LinearGradient(
          colors: [Color(0xFF8B5CF6), Color(0xFF22D3EE), Color(0xFFEC4899)],
        ).createShader(ringRect)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.2,
    );
    canvas.drawOval(
      ringRect.deflate(6),
      Paint()..color = const Color(0xFF7C3AED).withValues(alpha: 0.24),
    );

    // 4 Floating holographic cards around megaphone
    void drawHoloCard(Offset center, IconData icon, Color glow) {
      final r = RRect.fromRectAndRadius(
        Rect.fromCenter(center: center, width: 44, height: 40),
        const Radius.circular(10),
      );
      canvas.drawRRect(
        r,
        Paint()..color = const Color(0xFF15193B).withValues(alpha: 0.85),
      );
      canvas.drawRRect(
        r,
        Paint()
          ..color = glow.withValues(alpha: 0.75)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6,
      );
      final tp = TextPainter(
        text: TextSpan(
          text: String.fromCharCode(icon.codePoint),
          style: TextStyle(
            fontSize: 20,
            fontFamily: icon.fontFamily,
            package: icon.fontPackage,
            color: glow,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, center - Offset(tp.width / 2, tp.height / 2));
    }

    drawHoloCard(Offset(cx - 118, cy - 38), Icons.newspaper_rounded, const Color(0xFF38BDF8));
    drawHoloCard(Offset(cx - 126, cy + 32), Icons.calendar_month_rounded, const Color(0xFFA78BFA));
    drawHoloCard(Offset(cx + 112, cy - 42), Icons.event_available_rounded, const Color(0xFF60A5FA));
    drawHoloCard(Offset(cx + 118, cy + 34), Icons.rocket_launch_rounded, const Color(0xFFC084FC));

    // Tilted 3D glowing megaphone
    canvas.save();
    canvas.translate(cx, cy - 4);
    canvas.rotate(-0.24);

    // Handle
    final handle = RRect.fromRectAndRadius(
      const Rect.fromLTWH(-24, 18, 16, 42),
      const Radius.circular(7),
    );
    canvas.drawRRect(
      handle,
      Paint()
        ..shader = const LinearGradient(
          colors: [Color(0xFF6D28D9), Color(0xFF3B82F6)],
        ).createShader(handle.outerRect),
    );

    // Cone body
    final cone = Path()
      ..moveTo(-46, -16)
      ..lineTo(48, -42)
      ..lineTo(48, 42)
      ..lineTo(-46, 16)
      ..close();
    canvas.drawPath(
      cone,
      Paint()
        ..shader = const LinearGradient(
          colors: [Color(0xFF4F46E5), Color(0xFF8B5CF6), Color(0xFF22D3EE)],
          begin: Alignment.bottomLeft,
          end: Alignment.topRight,
        ).createShader(const Rect.fromLTWH(-46, -42, 96, 84)),
    );
    canvas.drawPath(
      cone,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.45)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6,
    );

    // Mouthpiece rim
    final rim = Rect.fromCenter(center: const Offset(48, 0), width: 18, height: 84);
    canvas.drawOval(
      rim,
      Paint()
        ..shader = const LinearGradient(
          colors: [Color(0xFF1E1B4B), Color(0xFF312E81)],
        ).createShader(rim),
    );
    canvas.drawOval(
      rim,
      Paint()
        ..color = const Color(0xFF38BDF8)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4,
    );

    // Back cap
    final tail = RRect.fromRectAndRadius(
      const Rect.fromLTWH(-58, -14, 14, 28),
      const Radius.circular(6),
    );
    canvas.drawRRect(tail, Paint()..color = const Color(0xFF7C3AED));

    // Sound beams
    final beamPaint = Paint()
      ..color = const Color(0xFF38BDF8).withValues(alpha: 0.85)
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 3.0;
    canvas.drawLine(const Offset(68, -22), const Offset(88, -32), beamPaint);
    canvas.drawLine(const Offset(72, 0), const Offset(95, 0), beamPaint);
    canvas.drawLine(const Offset(68, 22), const Offset(88, 32), beamPaint);

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _CategoryThumbPainter extends CustomPainter {
  final String catKey;
  _CategoryThumbPainter(this.catKey);

  @override
  void paint(Canvas canvas, Size size) {
    final bg = Rect.fromLTWH(0, 0, size.width, size.height);
    canvas.drawRect(
      bg,
      Paint()
        ..shader = const LinearGradient(
          colors: [Color(0xFF0B0E2C), Color(0xFF2B126B), Color(0xFF4C1D95)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ).createShader(bg),
    );
    final cx = size.width / 2;
    final cy = size.height / 2;
    canvas.drawCircle(
      Offset(cx, cy),
      size.height * 0.44,
      Paint()
        ..shader = RadialGradient(
          colors: [
            const Color(0xFF38BDF8).withValues(alpha: 0.25),
            Colors.transparent,
          ],
        ).createShader(Rect.fromCircle(center: Offset(cx, cy), radius: size.height * 0.44)),
    );

    final icon = _kCatMeta[catKey]?.icon ?? Icons.campaign_outlined;
    final glowBox = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset(cx, cy - 3), width: 52, height: 48),
      const Radius.circular(14),
    );
    canvas.drawRRect(
      glowBox,
      Paint()..color = const Color(0xFF1E1B4B).withValues(alpha: 0.8),
    );
    canvas.drawRRect(
      glowBox,
      Paint()
        ..shader = const LinearGradient(
          colors: [Color(0xFF38BDF8), Color(0xFFA855F7)],
        ).createShader(glowBox.outerRect)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0,
    );
    final tp = TextPainter(
      text: TextSpan(
        text: String.fromCharCode(icon.codePoint),
        style: TextStyle(
          fontSize: 28,
          fontFamily: icon.fontFamily,
          package: icon.fontPackage,
          color: const Color(0xFF67E8F9),
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, Offset(cx - tp.width / 2, cy - 3 - tp.height / 2));

    // Bottom luminous reflection bar
    canvas.drawLine(
      Offset(cx - 38, size.height * 0.84),
      Offset(cx + 38, size.height * 0.84),
      Paint()
        ..shader = const LinearGradient(
          colors: [Colors.transparent, Color(0xFF38BDF8), Colors.transparent],
        ).createShader(Rect.fromLTWH(cx - 38, 0, 76, 2))
        ..strokeWidth = 2.2,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

// ===========================================================================
// PUBLIC ANNOUNCEMENT DETAIL SCREEN (/announcements/:slug)
// ===========================================================================
class PublicAnnouncementDetailScreen extends ConsumerStatefulWidget {
  final String slug;
  const PublicAnnouncementDetailScreen({super.key, required this.slug});

  @override
  ConsumerState<PublicAnnouncementDetailScreen> createState() =>
      _PublicAnnouncementDetailScreenState();
}

class _PublicAnnouncementDetailScreenState
    extends ConsumerState<PublicAnnouncementDetailScreen> {
  bool _loading = true;
  String? _error;
  Map<String, dynamic>? _item;
  List<Map<String, dynamic>> _related = [];
  final _subEmailCtrl = TextEditingController();
  bool _subscribing = false;
  String? _subMsg;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant PublicAnnouncementDetailScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.slug != widget.slug) _load();
  }

  @override
  void dispose() {
    _subEmailCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await MasterApiService()
          .get('/api/public/website/announcements/${Uri.encodeComponent(widget.slug)}');
      final data = Map<String, dynamic>.from(res['data'] as Map? ?? {});
      if (!mounted) return;
      setState(() {
        _item = (data['item'] as Map?)?.cast<String, dynamic>();
        _related = (data['related'] as List? ?? [])
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Announcement not found or no longer public.';
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    final isWide = w >= 980;
    final item = _item;
    final catKey = '${item?['category'] ?? 'company_update'}'.toLowerCase();
    final meta = _kCatMeta[catKey] ??
        (
          label: 'Announcement',
          icon: Icons.campaign_outlined,
          accent: const Color(0xFF6D28D9),
        );

    return ShamiitPublicScaffold(
      activeNav: 'about',
      pageKey: 'announcements',
      child: Container(
        color: const Color(0xFFEEF0FA),
        padding: EdgeInsets.symmetric(
            horizontal: isWide ? 40 : 16, vertical: isWide ? 40 : 24),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1120),
            child: _loading
                ? const Padding(
                    padding: EdgeInsets.symmetric(vertical: 80),
                    child: Center(child: CircularProgressIndicator()),
                  )
                : item == null
                    ? Container(
                        padding: const EdgeInsets.all(36),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(18),
                        ),
                        child: Column(
                          children: [
                            const Icon(Icons.campaign_outlined,
                                size: 44, color: Color(0xFF6D28D9)),
                            const SizedBox(height: 12),
                            Text(_error ?? 'Announcement not found',
                                style: ShamiitPalette.sans(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w800,
                                    color: ShamiitPalette.ink)),
                            const SizedBox(height: 16),
                            ShamiitGradientButton(
                              label: '← All Public Announcements',
                              route: '/announcements',
                              onPressed: () => context.go('/announcements'),
                            ),
                          ],
                        ),
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          InkWell(
                            onTap: () => context.go('/announcements'),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.arrow_back_rounded,
                                    size: 16, color: Color(0xFF5B21B6)),
                                const SizedBox(width: 6),
                                Text('Back to Public Announcements',
                                    style: ShamiitPalette.sans(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w700,
                                        color: const Color(0xFF5B21B6))),
                              ],
                            ),
                          ),
                          const SizedBox(height: 18),
                          Container(
                            padding: EdgeInsets.all(isWide ? 34 : 20),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(20),
                              border:
                                  Border.all(color: const Color(0xFFE2E6F3)),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Wrap(
                                  spacing: 10,
                                  runSpacing: 8,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 11, vertical: 5),
                                      decoration: BoxDecoration(
                                        color: meta.accent.withValues(alpha: 0.1),
                                        borderRadius: BorderRadius.circular(99),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(meta.icon,
                                              size: 14, color: meta.accent),
                                          const SizedBox(width: 6),
                                          Text(meta.label,
                                              style: ShamiitPalette.sans(
                                                  fontSize: 12.2,
                                                  fontWeight: FontWeight.w700,
                                                  color: meta.accent)),
                                        ],
                                      ),
                                    ),
                                    Text(
                                      _formatShortDate(item['published_at'] ??
                                          item['created_at']),
                                      style: ShamiitPalette.sans(
                                          fontSize: 13,
                                          color: ShamiitPalette.inkMuted),
                                    ),
                                    Text(
                                      'By ${item['author_name'] ?? 'SHAMIIT Editorial Desk'}',
                                      style: ShamiitPalette.sans(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w600,
                                          color: ShamiitPalette.inkMuted),
                                    ),
                                    IconButton(
                                      tooltip: 'Copy share link',
                                      onPressed: () {
                                        Clipboard.setData(ClipboardData(
                                            text: '${Uri.base}'));
                                        showMasterToast(context,
                                            'Announcement link copied!');
                                      },
                                      icon: const Icon(Icons.share_outlined,
                                          size: 18,
                                          color: Color(0xFF5B21B6)),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 16),
                                Text(
                                  '${item['title'] ?? ''}',
                                  style: ShamiitPalette.serif(
                                    fontSize: isWide ? 34 : 25,
                                    color: const Color(0xFF0F172A),
                                    height: 1.22,
                                  ),
                                ),
                                if ('${item['summary'] ?? ''}'.isNotEmpty) ...[
                                  const SizedBox(height: 12),
                                  Text(
                                    stripMarkdownPlain('${item['summary']}'),
                                    style: ShamiitPalette.sans(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w600,
                                      color: const Color(0xFF475569),
                                      height: 1.55,
                                    ),
                                  ),
                                ],
                                const SizedBox(height: 20),
                                _AnnouncementCategoryThumbnail(
                                  categoryKey: catKey,
                                  coverImageUrl:
                                      '${item['cover_image_url'] ?? ''}',
                                  width: double.infinity,
                                  height: isWide ? 280 : 190,
                                ),
                                if ((item['division_tags'] as List? ?? [])
                                    .isNotEmpty) ...[
                                  const SizedBox(height: 16),
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 8,
                                    children: (item['division_tags'] as List)
                                        .map((dv) => Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      horizontal: 10,
                                                      vertical: 4),
                                              decoration: BoxDecoration(
                                                color: const Color(0xFFE0F2FE),
                                                borderRadius:
                                                    BorderRadius.circular(99),
                                              ),
                                              child: Text(
                                                _kDefaultDivisionLabels[
                                                        '$dv'.toLowerCase()] ??
                                                    '$dv'.toUpperCase(),
                                                style: ShamiitPalette.sans(
                                                  fontSize: 11.5,
                                                  fontWeight: FontWeight.w700,
                                                  color:
                                                      const Color(0xFF0369A1),
                                                ),
                                              ),
                                            ))
                                        .toList(),
                                  ),
                                ],
                                const SizedBox(height: 22),
                                MarkdownBody(
                                  data: '${item['body'] ?? ''}',
                                  selectable: true,
                                  styleSheet: MarkdownStyleSheet(
                                    p: ShamiitPalette.sans(
                                      fontSize: 15.5,
                                      color: const Color(0xFF1E293B),
                                      height: 1.75,
                                    ),
                                    h1: ShamiitPalette.serif(
                                        fontSize: 26,
                                        color: const Color(0xFF0F172A)),
                                    h2: ShamiitPalette.serif(
                                        fontSize: 22,
                                        color: const Color(0xFF0F172A)),
                                    h3: ShamiitPalette.sans(
                                        fontSize: 18,
                                        fontWeight: FontWeight.w700,
                                        color: const Color(0xFF0F172A)),
                                  ),
                                  onTapLink: (_, href, __) async {
                                    if (href == null || href.isEmpty) return;
                                    final uri = Uri.tryParse(href);
                                    if (uri != null) {
                                      await launchUrl(uri,
                                          mode: LaunchMode.externalApplication);
                                    }
                                  },
                                ),
                                if ('${item['video_url'] ?? ''}'
                                    .trim()
                                    .isNotEmpty) ...[
                                  const SizedBox(height: 22),
                                  Container(
                                    padding: const EdgeInsets.all(16),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFF5F3FF),
                                      borderRadius: BorderRadius.circular(14),
                                      border: Border.all(
                                          color: const Color(0xFFDDD6FE)),
                                    ),
                                    child: Row(
                                      children: [
                                        const Icon(
                                            Icons.play_circle_fill_rounded,
                                            size: 36,
                                            color: Color(0xFF6D28D9)),
                                        const SizedBox(width: 12),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                'Watch Briefing / Video',
                                                style: ShamiitPalette.sans(
                                                  fontSize: 14,
                                                  fontWeight: FontWeight.w700,
                                                  color:
                                                      const Color(0xFF4C1D95),
                                                ),
                                              ),
                                              Text(
                                                '${item['video_url']}',
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: ShamiitPalette.sans(
                                                    fontSize: 12,
                                                    color: ShamiitPalette
                                                        .inkMuted),
                                              ),
                                            ],
                                          ),
                                        ),
                                        ElevatedButton.icon(
                                          onPressed: () async {
                                            final uri = Uri.tryParse(
                                                '${item['video_url']}'.trim());
                                            if (uri != null) {
                                              await launchUrl(uri,
                                                  mode: LaunchMode
                                                      .externalApplication);
                                            }
                                          },
                                          icon: const Icon(
                                              Icons.open_in_new_rounded,
                                              size: 16),
                                          label: const Text('Watch'),
                                          style: ElevatedButton.styleFrom(
                                            backgroundColor:
                                                const Color(0xFF6D28D9),
                                            foregroundColor: Colors.white,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                                if ((item['attachments'] as List? ?? [])
                                    .isNotEmpty) ...[
                                  const SizedBox(height: 20),
                                  Container(
                                    padding: const EdgeInsets.all(16),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFF8FAFC),
                                      borderRadius: BorderRadius.circular(14),
                                      border: Border.all(
                                          color: const Color(0xFFE2E8F0)),
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          'Attachments & Press Resources',
                                          style: ShamiitPalette.sans(
                                            fontSize: 14,
                                            fontWeight: FontWeight.w800,
                                            color: const Color(0xFF0F172A),
                                          ),
                                        ),
                                        const SizedBox(height: 10),
                                        ...(item['attachments'] as List)
                                            .whereType<Map>()
                                            .map((att) {
                                          final aName =
                                              '${att['name'] ?? 'Download Document'}';
                                          final aUrl = '${att['url'] ?? ''}'.trim();
                                          return Padding(
                                            padding: const EdgeInsets.only(
                                                bottom: 6),
                                            child: InkWell(
                                              onTap: aUrl.isEmpty
                                                  ? null
                                                  : () async {
                                                      final uri = aUrl
                                                              .startsWith('http')
                                                          ? Uri.tryParse(aUrl)
                                                          : Uri.base.resolve(aUrl);
                                                      if (uri != null) {
                                                        await launchUrl(uri,
                                                            mode: LaunchMode
                                                                .externalApplication);
                                                      }
                                                    },
                                              child: Row(
                                                children: [
                                                  const Icon(
                                                      Icons.attach_file_rounded,
                                                      size: 17,
                                                      color: Color(0xFF6D28D9)),
                                                  const SizedBox(width: 8),
                                                  Expanded(
                                                    child: Text(
                                                      aName,
                                                      style: ShamiitPalette.sans(
                                                        fontSize: 13.2,
                                                        fontWeight:
                                                            FontWeight.w600,
                                                        color: const Color(
                                                            0xFF5B21B6),
                                                      ),
                                                    ),
                                                  ),
                                                  const Icon(
                                                      Icons.download_rounded,
                                                      size: 17,
                                                      color: Color(0xFF5B21B6)),
                                                ],
                                              ),
                                            ),
                                          );
                                        }),
                                      ],
                                    ),
                                  ),
                                ],
                                if ('${item['cta_url'] ?? ''}'.trim().isNotEmpty) ...[
                                  const SizedBox(height: 24),
                                  ShamiitGradientButton(
                                    label: '${item['cta_label'] ?? 'Learn More'}',
                                    route: '${item['cta_url']}',
                                    icon: Icons.open_in_new_rounded,
                                    onPressed: () async {
                                      final u = '${item['cta_url']}'.trim();
                                      if (u.startsWith('http://') ||
                                          u.startsWith('https://')) {
                                        final parsed = Uri.tryParse(u);
                                        if (parsed != null) {
                                          await launchUrl(parsed,
                                              mode: LaunchMode
                                                  .externalApplication);
                                        }
                                      } else {
                                        context.go(
                                            u.startsWith('/') ? u : '/$u');
                                      }
                                    },
                                  ),
                                ],
                              ],
                            ),
                          ),
                          const SizedBox(height: 22),
                          if (_related.isNotEmpty) ...[
                            Container(
                              padding: const EdgeInsets.all(22),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(18),
                                border: Border.all(
                                    color: const Color(0xFFE2E6F3)),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('More Public Announcements',
                                      style: ShamiitPalette.serif(
                                          fontSize: 21,
                                          color: ShamiitPalette.ink)),
                                  const SizedBox(height: 12),
                                  Wrap(
                                    spacing: 14,
                                    runSpacing: 14,
                                    children: _related.map((r) {
                                      return InkWell(
                                        onTap: () => context.go(
                                            '/announcements/${r['slug']}'),
                                        child: Container(
                                          width: isWide ? 250 : double.infinity,
                                          padding: const EdgeInsets.all(14),
                                          decoration: BoxDecoration(
                                            color: const Color(0xFFF8FAFC),
                                            borderRadius:
                                                BorderRadius.circular(12),
                                            border: Border.all(
                                                color: const Color(0xFFE2E8F0)),
                                          ),
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                _formatShortDate(
                                                    r['published_at']),
                                                style: ShamiitPalette.sans(
                                                    fontSize: 11.5,
                                                    color:
                                                        ShamiitPalette.inkMuted),
                                              ),
                                              const SizedBox(height: 5),
                                              Text(
                                                '${r['title'] ?? ''}',
                                                maxLines: 2,
                                                overflow: TextOverflow.ellipsis,
                                                style: ShamiitPalette.sans(
                                                    fontSize: 14,
                                                    fontWeight: FontWeight.w700,
                                                    color: ShamiitPalette.ink),
                                              ),
                                            ],
                                          ),
                                        ),
                                      );
                                    }).toList(),
                                  ),
                                ],
                              ),
                            ),
                          ],
                          const SizedBox(height: 18),
                          Container(
                            padding: const EdgeInsets.all(20),
                            decoration: BoxDecoration(
                              gradient: const LinearGradient(colors: [
                                Color(0xFF4C1D95),
                                Color(0xFF6D28D9)
                              ]),
                              borderRadius: BorderRadius.circular(18),
                            ),
                            child: Wrap(
                              spacing: 14,
                              runSpacing: 12,
                              alignment: WrapAlignment.spaceBetween,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  'Get notified whenever SHAMIIT publishes a new announcement:',
                                  style: ShamiitPalette.sans(
                                      fontSize: 14.5,
                                      fontWeight: FontWeight.w700,
                                      color: Colors.white),
                                ),
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    SizedBox(
                                      width: 240,
                                      child: TextField(
                                        controller: _subEmailCtrl,
                                        style: ShamiitPalette.sans(
                                            fontSize: 13,
                                            color: ShamiitPalette.ink),
                                        decoration: InputDecoration(
                                          hintText: 'Enter your email address',
                                          filled: true,
                                          fillColor: Colors.white,
                                          isDense: true,
                                          border: OutlineInputBorder(
                                              borderRadius:
                                                  BorderRadius.circular(10),
                                              borderSide: BorderSide.none),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    FilledButton(
                                      onPressed: _subscribing
                                          ? null
                                          : () async {
                                              setState(
                                                  () => _subscribing = true);
                                              try {
                                                final r = await MasterApiService()
                                                    .post(
                                                        '/api/public/website/announcements/subscribe',
                                                        {
                                                      'email':
                                                          _subEmailCtrl.text
                                                              .trim(),
                                                      'source_page':
                                                          'announcement_detail',
                                                    });
                                                if (mounted) {
                                                  setState(() {
                                                    _subMsg =
                                                        '${r['message'] ?? 'Subscribed!'}';
                                                    _subEmailCtrl.clear();
                                                  });
                                                }
                                              } catch (e) {
                                                if (mounted) {
                                                  setState(() =>
                                                      _subMsg = e.toString());
                                                }
                                              } finally {
                                                if (mounted) {
                                                  setState(() =>
                                                      _subscribing = false);
                                                }
                                              }
                                            },
                                      child: const Text('Subscribe →'),
                                    ),
                                  ],
                                ),
                                if (_subMsg != null)
                                  Text(_subMsg!,
                                      style: ShamiitPalette.sans(
                                          fontSize: 12.5,
                                          color: Colors.white)),
                              ],
                            ),
                          ),
                        ],
                      ),
          ),
        ),
      ),
    );
  }
}
