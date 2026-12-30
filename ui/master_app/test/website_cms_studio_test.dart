import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shamiit_core/shamiit_core.dart';
import 'package:master_shamiit_com/platform/screens/platform_website_studio_screen.dart';

class _CmsHttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) => _CmsHttpClient();
}

class _CmsHttpClient implements HttpClient {
  @override
  bool autoUncompress = true;

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async =>
      _CmsHttpRequest(method, url);

  @override
  Future<HttpClientRequest> getUrl(Uri url) => openUrl('GET', url);

  @override
  Future<HttpClientRequest> postUrl(Uri url) => openUrl('POST', url);

  @override
  void close({bool force = false}) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _CmsHttpRequest implements HttpClientRequest {
  _CmsHttpRequest(this.method, this.uri);
  @override
  final String method;
  @override
  final Uri uri;
  final _headers = _CmsHttpHeaders();

  @override
  HttpHeaders get headers => _headers;
  @override
  Encoding encoding = utf8;

  @override
  void add(List<int> data) {}

  @override
  Future<void> addStream(Stream<List<int>> stream) async {}

  @override
  Future<HttpClientResponse> close() async {
    final p = uri.path;
    Map<String, dynamic> body;
    if (p.endsWith('/platform/auth/me')) {
      body = {
        'success': true,
        'data': {
          'id': 'u-owner-1',
          'email': 'owner@shamiit.com',
          'role': 'company_owner',
          'is_platform_owner': true,
          'permissions': ['*'],
        },
      };
    } else if (p.endsWith('/platform/website/overview')) {
      body = {
        'success': true,
        'data': {
          'pages': [
            {
              'page_key': 'home',
              'nav_label': 'Home',
              'slug': '/',
              'hero_title': 'Intelligent Software',
              'hero_highlight': 'Engineered for Scale',
              'hero_badge': 'SHAMIIT Enterprise',
              'seo_title': 'SHAMIIT | AI & Cloud Engineering',
              'sections_json': {
                'cta_banner': {'show': true}
              },
            },
          ],
          'settings': [
            {
              'setting_key': 'header',
              'value_json': {
                'brand_name': 'SHAMIIT',
                'legal_subtitle': 'Shami Innovation and Technologies LLP',
                'portal_label': 'Portal',
                'cta_label': 'Start a Project',
                'show_store_tab': true,
                'show_cart_icon': true,
              },
            },
            {
              'setting_key': 'footer',
              'value_json': {
                'email': 'info@shamiit.com',
                'phone': '+91 95484 50539',
                'quick_links': [
                  {'label': 'Solutions', 'route': '/solutions', 'external': false},
                ],
                'product_links': [
                  {
                    'label': 'Offcampuscareer',
                    'route': 'https://offcampuscareer.com',
                    'external': true,
                  },
                ],
                'legal_links': [
                  {'label': 'Privacy Policy', 'route': '/privacy-policy'},
                ],
                'socials': [
                  {
                    'name': 'LinkedIn',
                    'icon': 'linkedin',
                    'href': 'https://linkedin.com/company/shamiit',
                  },
                ],
              },
            },
            {
              'setting_key': 'global',
              'value_json': {'llpin': 'ABZ-3395'},
            },
            {
              'setting_key': 'booking',
              'value_json': {
                'timezone': 'Asia/Kolkata',
                'platform': 'Google Meet',
                'slots': ['11:00 AM', '03:00 PM'],
              },
            },
            {
              'setting_key': 'careers',
              'value_json': {
                'culture_title': 'Life at SHAMIIT',
                'culture_body': 'Build scalable cloud & AI systems.',
                'categories': ['Engineering', 'AI Research'],
              },
            },
            {
              'setting_key': 'seo_company',
              'value_json': {
                'organization_name': 'SHAMIIT',
                'google_site_verification': 'g-verified-1',
                'knows_about': ['Cloud ERP', 'AI Agents'],
                'same_as': ['https://linkedin.com/company/shamiit'],
              },
            },
          ],
          'products': [
            {
              'product_key': 'edushamiit',
              'name': 'EduSHAMIIT Cloud ERP',
              'category': 'Education SaaS',
              'short_desc': 'Unified institutional cloud platform.',
              'href': '/school-erp',
              'catalog_group': 'platform',
              'status': 'Live',
            },
          ],
          'services': [
            {
              'service_key': 'ai_eng',
              'name': 'Enterprise AI Engineering',
              'category_title': 'AI & Automation',
              'short_desc': 'Production RAG and agent orchestration.',
            },
          ],
          'industries': [
            {
              'industry_key': 'edtech',
              'title': 'Higher Ed & K-12',
              'short_desc': 'Multi-campus ERP transformations.',
            },
          ],
          'portfolio': [
            {
              'project_key': 'erp_grid',
              'title': 'Multi-Campus ERP Rollout',
              'category': 'EdTech',
              'status': 'Live',
              'short_desc': 'Unified 120k learners.',
            },
          ],
          'faqs': [
            {
              'faq_key': 'sla',
              'question': 'What uptime SLA do you provide?',
              'answer': '99.9% enterprise availability SLA.',
            },
          ],
          'testimonials': [
            {
              'testimonial_key': 't1',
              'author_name': 'Dr. R. Verma',
              'author_role': 'Director',
              'quote': 'SHAMIIT transformed our academic operations.',
            },
          ],
          'redirects': [
            {
              'id': 'r1',
              'http_status': 301,
              'source_path': '/old-erp',
              'target_path': '/school-erp',
              'rationale': 'Canonical ERP slug consolidation',
            },
          ],
          'project_enquiries': [
            {
              'id': 'e1',
              'reference_number': 'ENQ-2026-01',
              'full_name': 'Ananya Gupta',
              'company_name': 'Apex Systems',
              'email': 'ananya@apex.test',
              'project_type': 'Cloud ERP',
              'estimated_timeline': '8 weeks',
              'project_details': 'Custom multi-branch ERP migration.',
              'status': 'new',
              'created_at': '2026-12-30T11:35:00Z',
            },
          ],
          'meeting_bookings': [
            {
              'id': 'b1',
              'reference_number': 'MTG-2026-01',
              'full_name': 'Vikram Rao',
              'email': 'vikram@rao.test',
              'booking_date': '2026-12-31',
              'time_slot': '11:00 AM',
              'meeting_purpose': 'Enterprise Demo',
              'discussion_notes': 'Discuss 5,000-user deployment.',
              'status': 'confirmed',
              'created_at': '2026-12-30T10:15:00Z',
            },
          ],
          'blogs': [
            {
              'post_key': 'gen-ai-sme',
              'title': 'Generative AI Adoption in Indian SMEs',
              'slug': 'generative-ai-adoption-in-indian-smes',
              'category': 'AI Research',
              'author_name': 'Vinay Prem Upadhyay',
              'read_time': '10 min read',
              'is_published': true,
              'is_featured': true,
              'view_count': 42,
              'comment_count': 1,
              'pending_comments_count': 1,
              'focus_keyword': 'generative ai',
              'seo_title': 'Generative AI Adoption in Indian SMEs | SHAMIIT Insights',
              'seo_description':
                  'Practical ROI framework for generative AI engineering across Indian SMEs and growing mid-market teams.',
              'content_md': '## Overview\n${List.filled(320, 'generative ai').join(' ')}',
            },
          ],
          'blog_comments_summary': {
            'total_comments': 1,
            'pending_comments': 1,
          },
          'legal_docs': [
            {
              'doc_key': 'privacy_policy',
              'title': 'Privacy Policy',
              'subtitle': 'DPDP Act Compliant',
              'slug': 'privacy-policy',
              'badge': 'DPDP 2023',
              'effective_date': '2026-01-01',
            },
          ],
          'shop_items': [
            {
              'sku': 'APNA-SCH-STD',
              'title': 'Apna School Edition',
              'product_key': 'apna_school',
              'edition': 'Standard Yearly',
              'regular_price_inr': 19999,
              'sale_price_inr': 14999,
              'badge_text': 'Active',
            },
          ],
          'shop_orders': [
            {
              'id': 'ord1',
              'order_ref': 'ORD-2026-88',
              'customer_name': 'Suresh Nair',
              'customer_email': 'suresh@nair.test',
              'customer_phone': '+91 98111 00000',
              'organization_name': 'Beacon Public School',
              'subtotal_inr': 14999,
              'status': 'paid',
              'license_key': 'LIC-SHM-8821',
              'created_at': '2026-12-30T09:00:00Z',
            },
          ],
          'careers_summary': {
            'active_public_jobs': 2,
            'total_jobs': 4,
          },
        },
      };
    } else if (p.endsWith('/platform/website/blog-comments')) {
      body = {
        'success': true,
        'data': {
          'items': [
            {
              'id': 'c1',
              'author_name': 'Meera Iyer',
              'author_email': 'meera@test.org',
              'post_title': 'Generative AI Adoption in Indian SMEs',
              'comment_body': 'Great practical cost breakdown!',
              'status': 'pending',
              'is_staff_reply': false,
              'is_pinned': false,
            },
          ],
          'kpis': {'total': 1, 'pending': 1},
          'total': 1,
        },
      };
    } else if (p.contains('lookups')) {
      body = {'success': true, 'data': {'keys': []}};
    } else {
      body = {'success': true, 'data': {}};
    }
    return _CmsHttpResponse(utf8.encode(jsonEncode(body)));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _CmsHttpHeaders implements HttpHeaders {
  _CmsHttpHeaders([Map<String, List<String>>? initial])
      : _map = initial ?? {};
  final Map<String, List<String>> _map;
  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {
    _map[name.toLowerCase()] = ['$value'];
  }

  @override
  void add(String name, Object value, {bool preserveHeaderCase = false}) {
    _map.putIfAbsent(name.toLowerCase(), () => []).add('$value');
  }

  @override
  String? value(String name) => _map[name.toLowerCase()]?.firstOrNull;

  @override
  List<String>? operator [](String name) => _map[name.toLowerCase()];

  @override
  void forEach(void Function(String name, List<String> values) action) {
    _map.forEach(action);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _CmsHttpResponse extends Stream<List<int>> implements HttpClientResponse {
  _CmsHttpResponse(this._bytes);
  final List<int> _bytes;
  @override
  int get statusCode => 200;
  @override
  int get contentLength => _bytes.length;
  @override
  bool get isRedirect => false;
  @override
  bool get persistentConnection => false;
  @override
  String get reasonPhrase => 'OK';
  @override
  List<RedirectInfo> get redirects => const [];
  @override
  HttpHeaders get headers => _CmsHttpHeaders({
        'content-type': ['application/json; charset=utf-8'],
      });
  @override
  HttpClientResponseCompressionState get compressionState =>
      HttpClientResponseCompressionState.notCompressed;
  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int> event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) {
    return Stream<List<int>>.fromIterable([_bytes]).listen(
      onData,
      onError: onError,
      onDone: onDone,
      cancelOnError: cancelOnError,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
    HttpOverrides.global = _CmsHttpOverrides();
  });

  setUp(() {
    ApiService().clearCache();
    HttpOverrides.global = _CmsHttpOverrides();
    SharedPreferences.setMockInitialValues({
      'platform_auth_token': 'test.jwt.token',
      'platform_user_json': jsonEncode({
        'id': 'u-owner-1',
        'email': 'owner@shamiit.com',
        'role': 'company_owner',
        'is_platform_owner': true,
        'permissions': ['*'],
      }),
    });
  });

  testWidgets('All 10 Website CMS tabs render modern grids cleanly without overflow',
      (tester) async {
    await HttpOverrides.runWithHttpOverrides(() async {
      tester.view.physicalSize = const Size(1440, 920);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: buildMasterTheme(brightness: Brightness.light),
            home: const Scaffold(
              body: PlatformWebsiteStudioScreen(initialTab: 0),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      Future<void> tapTab(String label) async {
        final tabFinder = find.descendant(
          of: find.byType(PlatformTabBar),
          matching: find.textContaining(label),
        );
        await tester.ensureVisible(tabFinder);
        await tester.tap(tabFinder);
        await tester.pumpAndSettle();
      }

      // Tab 0: Header & Footer
      expect(find.text('LIVE NAVBAR PREVIEW'), findsOneWidget);
      await tester.tap(find.textContaining('Footer Columns & Links'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Footer Column 2: Quick Links'), findsOneWidget);

      // Tab 1: Pages (Grid + Cards)
      await tapTab('Pages');
      expect(find.text('Website Pages & Hero/SEO Settings'), findsOneWidget);
      await tester.tap(find.text('Cards'));
      await tester.pumpAndSettle();
      expect(find.text('Home'), findsOneWidget);

      // Tab 2: Products & External
      await tapTab('Products & External');
      expect(find.text('Products, Store Platforms & R&D Pipeline'), findsOneWidget);
      expect(find.text('EduSHAMIIT Cloud ERP'), findsOneWidget);

      // Tab 3: Store SKUs & Orders
      await tapTab('Store SKUs & Orders');
      expect(find.text('Commercial Store Software SKUs'), findsOneWidget);
      await tester.tap(find.textContaining('Customer License Orders'));
      await tester.pumpAndSettle();
      expect(find.text('ORD-2026-88'), findsOneWidget);
      expect(find.text('Ordered At'), findsOneWidget);

      // Tab 4: Services & Sectors
      await tapTab('Services & Sectors');
      expect(find.textContaining('Solutions & Engineering Services'), findsOneWidget);
      await tester.tap(find.textContaining('Industries (1)'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Target Industry Sectors'), findsOneWidget);
      await tester.tap(find.textContaining('Portfolio Projects (1)'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Featured Portfolio Case Studies'), findsOneWidget);

      // Tab 5: Blogs, Legal & FAQs
      await tapTab('Blogs, Legal & FAQs');
      expect(find.text('SEO Articles & Publishing Studio'), findsOneWidget);
      expect(find.text('Generative AI Adoption in Indian SMEs'), findsOneWidget);
      await tester.tap(find.textContaining('Comments (1)'));
      await tester.pumpAndSettle();
      expect(find.text('Reader Comments & Replies Moderation'), findsOneWidget);
      await tester.tap(find.textContaining('Legal Docs (1)'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Governance & Legal Policies'), findsOneWidget);
      await tester.tap(find.textContaining('FAQs (1)'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Frequently Asked Questions'), findsOneWidget);
      await tester.tap(find.textContaining('Testimonials (1)'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Client Testimonials'), findsOneWidget);

      // Tab 6: Meeting Bookings
      await tapTab('Meeting Bookings');
      expect(find.textContaining('Consultation & Demo Bookings'), findsOneWidget);
      expect(find.text('Vikram Rao'), findsOneWidget);
      expect(find.text('Booked At'), findsOneWidget);

      // Tab 7: Project Enquiries
      await tapTab('Project Enquiries');
      expect(find.textContaining('Start-a-Project Leads'), findsOneWidget);
      expect(find.text('Received At'), findsOneWidget);
      expect(find.textContaining('05:05 PM'), findsOneWidget);

      // Tab 8: Careers Control
      await tapTab('Careers Control');
      expect(find.textContaining('Live Public Openings'), findsOneWidget);

      // Tab 9: SEO & Redirects
      await tapTab('SEO & Redirects');
      expect(find.textContaining('Active 301 Redirect Mappings'), findsOneWidget);
      expect(find.text('/old-erp'), findsOneWidget);

      expect(tester.takeException(), isNull);
    }, _CmsHttpOverrides());
  });

  testWidgets('Website CMS renders cleanly on mobile viewport without overflow',
      (tester) async {
    await HttpOverrides.runWithHttpOverrides(() async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: buildMasterTheme(brightness: Brightness.light),
            home: const Scaffold(
              body: PlatformWebsiteStudioScreen(initialTab: 5),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Website CMS, Store & Footer Studio'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }, _CmsHttpOverrides());
  });
}
