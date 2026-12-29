import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show debugDefaultTargetPlatformOverride;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shamiit_core/shamiit_core.dart';
import 'package:master_shamiit_com/app_router.dart';
import 'package:master_shamiit_com/main.dart';
import 'package:master_shamiit_com/platform/global_search_palette.dart';
import 'package:master_shamiit_com/platform/platform_providers.dart';
import 'package:master_shamiit_com/platform/platform_shell_screen.dart';
import 'package:master_shamiit_com/widgets/deferred_screen.dart';
import 'package:master_shamiit_com/screens/auth/company_login_screen.dart';
import 'package:master_shamiit_com/screens/auth/partner_activation_screen.dart';
import 'package:master_shamiit_com/platform/screens/platform_analytics_screen.dart';
import 'package:master_shamiit_com/platform/screens/platform_compliance_screen.dart';
import 'package:master_shamiit_com/platform/screens/platform_dashboard_screen.dart';
import 'package:master_shamiit_com/platform/screens/platform_data_backups_screen.dart';
import 'package:master_shamiit_com/platform/screens/platform_domains_screen.dart';
import 'package:master_shamiit_com/platform/screens/platform_identity_hub_screen.dart';
import 'package:master_shamiit_com/platform/screens/platform_institute_register_screen.dart';
import 'package:master_shamiit_com/platform/screens/platform_institutes_screen.dart';
import 'package:master_shamiit_com/platform/screens/platform_subscriptions_screen.dart';
import 'package:master_shamiit_com/platform/screens/platform_support_sessions_screen.dart';
import 'package:master_shamiit_com/platform/screens/platform_tickets_screen.dart';
import 'package:master_shamiit_com/admin/tickets/contact_queries_screen.dart';
import 'package:master_shamiit_com/screens/public/company_home_screen.dart';
import 'package:master_shamiit_com/screens/public/products_about_screens.dart';
import 'package:master_shamiit_com/screens/public/public_website_provider.dart';
import 'package:master_shamiit_com/screens/public/widgets/shamiit_public_scaffold.dart';

class _FakeHttpOverrides extends HttpOverrides {
  static final List<String> recordedPaths = [];

  @override
  HttpClient createHttpClient(SecurityContext? context) => _FakeHttpClient();
}

class _FakeHttpClient implements HttpClient {
  @override
  bool autoUncompress = true;

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async =>
      _FakeHttpClientRequest(url);

  @override
  Future<HttpClientRequest> getUrl(Uri url) => openUrl('GET', url);

  @override
  Future<HttpClientRequest> postUrl(Uri url) => openUrl('POST', url);

  @override
  void close({bool force = false}) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _FakeHttpClientRequest implements HttpClientRequest {
  _FakeHttpClientRequest(this.uri);
  @override
  final Uri uri;
  final _headers = _FakeHttpHeaders();
  final _buffer = <int>[];

  @override
  HttpHeaders get headers => _headers;

  @override
  Encoding encoding = utf8;

  @override
  void add(List<int> data) => _buffer.addAll(data);

  @override
  Future<void> addStream(Stream<List<int>> stream) async {
    await for (final chunk in stream) {
      _buffer.addAll(chunk);
    }
  }

  @override
  Future<HttpClientResponse> close() async {
    final p = uri.path;
    _FakeHttpOverrides.recordedPaths.add(p);
    Map<String, dynamic> payload = {'success': true, 'data': {}};
    int code = 200;

    if (p.endsWith('/platform/auth/login') || p.endsWith('/api/auth/login')) {
      code = 401;
      payload = {'success': false, 'detail': 'Invalid platform credentials'};
    } else if (p.endsWith('/platform/auth/me')) {
      payload = {
        'success': true,
        'data': {
          'id': 'u-owner-1',
          'email': 'owner@shamiit.com',
          'full_name': 'SHAMIIT Owner',
          'role': 'company_owner',
          'is_platform_owner': true,
          'permissions': ['*'],
        },
      };
    } else if (p.endsWith('/api/auth/verify-otp')) {
      payload = {'success': true, 'message': 'OTP verified successfully'};
    } else if (p.endsWith('/api/auth/reset-password')) {
      payload = {'success': true, 'message': 'Password reset successfully'};
    } else if (p.endsWith('/platform/auth/logout') || p.endsWith('/api/auth/logout')) {
      code = 401;
      payload = {'success': false, 'detail': 'Not authenticated'};
    } else if (p.endsWith('/api/public/overview')) {
      payload = {
        'success': true,
        'data': {
          'config': {'company_name': 'SHAMIIT', 'system_title': 'SHAMIIT Master'},
          'stats': {'partners': 2, 'institutes': 14},
          'plans': [
            {
              'code': 'growth_partner',
              'name': 'Growth Partner',
              'description': 'Up to 50 institutes',
              'monthly_fee': 24999,
              'max_institutes': 50,
            }
          ],
        },
      };
    } else if (p.endsWith('/api/master/dashboard')) {
      payload = {
        'success': true,
        'data': {
          'kpis': {
            'total_partners': 2,
            'active_partners': 2,
            'trial_partners': 0,
            'suspended_partners': 0,
            'total_institutes_managed': 14,
            'total_students_managed': 6200,
            'mrr_inr': 99998,
            'avg_health_score': 99.5,
            'collected_revenue': 117997,
            'pending_invoices': 0,
          },
          'recent_partners': [
            {
              'id': 'p1',
              'partner_code': 'PRT-001',
              'company_name': 'Apex EduPartners',
              'owner_email': 'apex@partner.edu',
              'primary_domain': 'partners.apex.edu',
              'plan_code': 'growth_partner',
              'institutes_count_reported': 8,
              'max_institutes_quota': 50,
              'monthly_base_fee': 24999,
              'status': 'active',
              'health_score': 100,
            }
          ],
          'recent_audit': [
            {
              'id': 'a1',
              'actor_email': 'owner@shamiit.com',
              'action': 'partner_created',
              'resource_type': 'partner',
              'severity': 'info',
            }
          ],
          'growth_chart': [
            {'month': 'Nov 26', 'partners': 2, 'institutes': 12, 'invoiced': 50000, 'collected': 50000},
            {'month': 'Dec 26', 'partners': 3, 'institutes': 35, 'invoiced': 70000, 'collected': 70000},
          ],
          'revenue_chart': [
            {'month': 'Nov 26', 'partners': 2, 'institutes': 12, 'invoiced': 50000, 'collected': 50000},
            {'month': 'Dec 26', 'partners': 3, 'institutes': 35, 'invoiced': 70000, 'collected': 70000},
          ],
          'plan_breakdown': [
            {'plan_code': 'growth_partner', 'partners_count': 2, 'mrr_inr': 29998, 'institutes_count': 14}
          ],
        },
      };
    } else if (p.endsWith('/api/master/analytics')) {
      payload = {
        'success': true,
        'data': {
          'kpis': {'total_partners': 2, 'active_partners': 2, 'trial_partners': 0, 'mrr_inr': 54998, 'arpu_inr': 27499, 'total_institutes': 35, 'total_students': 6200, 'avg_health_score': 99.0},
          'monthly_series': [
            {'month': 'Nov 26', 'mrr_run_rate': 40000, 'collected_cash': 38000, 'partners': 2, 'institutes': 20},
            {'month': 'Dec 26', 'mrr_run_rate': 54998, 'collected_cash': 52000, 'partners': 3, 'institutes': 35},
          ],
          'plan_mix': [{'plan_code': 'growth_partner', 'partners': 2, 'mrr_inr': 29998}],
          'regional_distribution': [{'region': 'IN-NORTH', 'partners': 2, 'institutes': 20, 'students': 4200, 'mrr_inr': 29998}],
          'entitlement_adoption': [{'module_key': 'core_erp', 'enabled_partners': 2, 'total_rows': 2}],
          'top_partners': [],
        },
      };
    } else if (p.endsWith('/api/master/api-logs')) {
      payload = {'success': true, 'data': {'logs': [], 'partner_keys': []}};
    } else if (p.endsWith('/api/master/compliance')) {
      payload = {'success': true, 'data': {'agreements': [], 'partner_compliance': [], 'policies': []}};
    } else if (p.endsWith('/api/master/backups')) {
      payload = {'success': true, 'data': {'database': {'db_size': '14 MB'}, 'tables': [], 'storage_backend': 'Supabase Postgres 15'}};
    } else if (p.endsWith('/api/master/partners')) {
      payload = {
        'success': true,
        'data': {
          'total': 1,
          'items': [
            {
              'id': 'p1',
              'partner_code': 'PRT-001',
              'company_name': 'Apex EduPartners',
              'owner_name': 'Ravi Verma',
              'owner_email': 'apex@partner.edu',
              'primary_domain': 'partners.apex.edu',
              'plan_code': 'growth_partner',
              'institutes_count_reported': 8,
              'max_institutes_quota': 50,
              'revenue_share_pct': 15,
              'monthly_base_fee': 24999,
              'health_score': 100,
              'status': 'active',
            }
          ],
        },
      };
    } else if (p.endsWith('/api/work/overview')) {
      payload = {
        'success': true,
        'data': {
          'sprints': [
            {'id': 's1', 'name': 'Sprint 14', 'status': 'active'}
          ],
          'items': [
            {
              'id': 'w1',
              'item_key': 'SHM-101',
              'title': 'Provision Custom Partner SSL',
              'status': 'todo',
              'priority': 'high',
              'assignee_name': 'Aarav Sharma',
            }
          ],
        },
      };
    } else if (p.endsWith('/api/leaderboard/overview')) {
      payload = {
        'success': true,
        'data': {
          'rankings': [
            {
              'user_id': 'u1',
              'full_name': 'Aarav Sharma',
              'designation': 'Founder & CEO',
              'total_xp': 1250,
              'streak_days': 12,
              'level_name': 'Architect',
              'badge_emoji': '🏆',
            }
          ],
          'badges': [
            {'title': 'Partner Pioneer', 'description': 'First 5 Partners', 'icon_emoji': '🚀', 'xp_reward': 250}
          ],
          'recent_events': [
            {'recipient_name': 'Aarav Sharma', 'title': 'Zero Downtime Release', 'category': 'ops', 'xp_delta': 100}
          ],
        },
      };
    } else if (p.endsWith('/api/profile')) {
      payload = {
        'success': true,
        'data': {
          'email': 'owner@shamiit.com',
          'full_name': 'Aarav Sharma',
          'role_name': 'Company Owner',
          'preferred_theme': 'Light',
          'preferred_primary_color': '#10B981',
          'mfa_enabled': false,
          'xp': {'current_level': 4, 'total_xp': 1250},
        },
      };
    } else if (p.endsWith('/api/auth/sessions')) {
      payload = {
        'success': true,
        'data': [
          {'id': 'sess1', 'ip_address': '127.0.0.1', 'user_agent': 'Chrome'}
        ],
      };
    } else if (p.endsWith('/api/infra/overview')) {
      payload = {
        'success': true,
        'data': {
          'host': {'cpu_pct': 18.2, 'memory_pct': 42.0, 'disk_pct': 31.5},
          'postgres': {'total_conns': 6, 'active_conns': 1, 'db_size': '14 MB'},
          'redis': {'healthy': true, 'host': 'master-redis'},
          'api_metrics': {'reqs_24h': 420, 'avg_ms': 9.4, 'err_5xx': 0},
          'supabase': {
            'auth_healthy': true,
            'rest_healthy': true,
            'storage_healthy': true,
            'stored_files': 2,
          },
        },
      };
    } else if (p.endsWith('/api/audit-logs') || p.endsWith('/api/notifications')) {
      payload = {'success': true, 'data': []};
    } else if (p.endsWith('/api/ai-chat/sessions')) {
      payload = {
        'success': true,
        'data': [
          {'id': 'ai1', 'title': 'Partner Metrics'}
        ],
      };
    } else if (p.endsWith('/api/identity/admin/overview')) {
      payload = {
        'success': true,
        'data': {
          'total_orgs': 2,
          'active_domains': 1,
          'total_identities': 3,
          'active_sso_sessions': 2,
          'pending_webhooks': 0,
        },
      };
    } else if (p.endsWith('/api/identity/admin/organizations')) {
      payload = {
        'success': true,
        'data': {
          'total': 2,
          'items': [
            {
              'id': 'org-1',
              'code': 'SHAMIIT-HQ',
              'name': 'Shami Innovation and Technologies LLP',
              'org_type': 'COMPANY_HQ',
              'app_code': 'master',
              'status': 'active',
              'primary_domain': 'shamiit.com',
              'owner_email': 'owner@shamiit.com',
              'domain_count': 1,
              'membership_count': 6,
              'payment_device_count': 1,
              'sms_device_count': 1,
            },
            {
              'id': 'org-2',
              'code': 'PRT-001',
              'name': 'Apex EduPartners',
              'org_type': 'PARTNER',
              'app_code': 'edushamiit_partners',
              'status': 'active',
              'primary_domain': null,
              'owner_email': 'apex@partner.edu',
              'domain_count': 0,
              'membership_count': 2,
              'payment_device_count': 0,
              'sms_device_count': 0,
            },
          ],
        },
      };
    } else if (p.endsWith('/api/identity/admin/users')) {
      payload = {
        'success': true,
        'total': 1,
        'data': {
          'total': 1,
          'items': [
            {
              'id': 'uid-1',
              'email': 'owner@shamiit.com',
              'display_name': 'Aarav Sharma',
              'status': 'active',
              'mfa_enabled': true,
              'org_count': 2,
              'active_session_count': 1,
            },
          ],
        },
      };
    } else if (p.endsWith('/api/identity/admin/service-clients')) {
      payload = {'success': true, 'total': 0, 'data': []};
    } else if (p.endsWith('/api/identity/admin/webhook-outbox')) {
      payload = {'success': true, 'total': 0, 'data': []};
    } else if (p.endsWith('/api/platform/global-search')) {
      payload = {
        'success': true,
        'data': {
          'query': uri.queryParameters['q'] ?? '',
          'total': 1,
          'items': [
            {
              'category': 'partners',
              'badge': 'Partner 360',
              'entity_type': 'partner',
              'id': 'p1',
              'title': 'Apex EduPartners',
              'subtitle': 'PRT-001 • partners.apex.edu',
              'route': '/platform/institutes/p1',
              'status': 'active',
              'permission': null,
            },
          ],
        },
      };
    } else if (p.contains('/api/ai-chat/sessions/') && p.endsWith('/messages')) {
      payload = {
        'success': true,
        'data': [
          {'role': 'user', 'content': 'Summarize active partners'},
          {'role': 'assistant', 'content': 'You currently manage **2 Partners**.'},
        ],
      };
    }

    return _FakeHttpClientResponse(utf8.encode(jsonEncode(payload)), statusCode: code);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _FakeHttpClientResponse extends Stream<List<int>> implements HttpClientResponse {
  _FakeHttpClientResponse(this._bytes, {this.statusCode = 200});
  final List<int> _bytes;
  final _headers = _FakeHttpHeaders();

  @override
  final int statusCode;

  @override
  int get contentLength => _bytes.length;

  @override
  HttpHeaders get headers => _headers;

  @override
  bool get isRedirect => false;

  @override
  bool get persistentConnection => false;

  @override
  String get reasonPhrase => 'OK';

  @override
  List<RedirectInfo> get redirects => const [];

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

class _FakeHttpHeaders implements HttpHeaders {
  @override
  List<String>? operator [](String name) => null;
  @override
  void add(String name, Object value, {bool preserveHeaderCase = false}) {}
  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {}
  @override
  String? value(String name) => null;
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
    HttpOverrides.global = _FakeHttpOverrides();
    SharedPreferences.setMockInitialValues({});
    MasterConfig.setBaseUrlForTest('http://localhost:9080');
  });

  Future<void> pumpViewport(
    WidgetTester tester,
    Size size,
    Widget child,
  ) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: buildMasterTheme(brightness: Brightness.light),
          home: Scaffold(body: child),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    final ex = tester.takeException();
    expect(ex, isNull, reason: 'Unexpected Flutter exception on ${child.runtimeType} at $size: $ex');
  }

  test('MasterConfig routes ephemeral Flutter dev ports to :9000 and keeps Nginx/prod same-origin', () {
    expect(
      MasterConfig.resolveWebBaseUrl(Uri.parse('http://localhost:49852/login')),
      equals('http://localhost:9000'),
    );
    expect(
      MasterConfig.resolveWebBaseUrl(Uri.parse('http://127.0.0.1:51234/login')),
      equals('http://127.0.0.1:9000'),
    );
    expect(
      MasterConfig.resolveWebBaseUrl(Uri.parse('http://localhost:9080/login')),
      equals('http://localhost:9080'),
    );
    expect(
      MasterConfig.resolveWebBaseUrl(Uri.parse('https://shamiit.com/login')),
      equals('https://shamiit.com'),
    );
  });

  testWidgets('Public CompanyHomeScreen & Login render cleanly across desktop and mobile without overflow',
      (tester) async {
    for (final size in [const Size(1440, 960), const Size(390, 844)]) {
      await pumpViewport(tester, size, const CompanyHomeScreen());
      expect(find.textContaining('SHAMIIT'), findsWidgets);

      await pumpViewport(tester, size, const CompanyLoginScreen());
      expect(find.textContaining('Sign In'), findsWidgets);
    }
  });

  testWidgets('Route guard blocks unauthenticated access to /console/dashboard and redirects to /login',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    final container = ProviderContainer();
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const ShamiitMasterApp(),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));

    final router = container.read(masterRouterProvider);
    router.go('/console/dashboard');
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 200));

    expect(router.routeInformationProvider.value.uri.path, equals('/login'));
  });

  testWidgets('Key EduSHAMIIT parity screens render cleanly on mobile, laptop and desktop without overflow',
      (tester) async {
    AppConfig.configureForTesting(useLiveApi: false, webSameOrigin: 'http://localhost:9080');
    final screens = <Widget>[
      const PlatformDashboardScreen(),
      const PlatformInstitutesScreen(),
      const PlatformInstituteRegisterScreen(),
      const PlatformDomainsScreen(),
      const PlatformSubscriptionsScreen(),
      const PlatformSupportSessionsScreen(),
      const AdminInstitutesScreen(),
      const WorkManagementScreen(initialTabIndex: 0),
      const LeaderboardXpScreen(),
      const MyProfileScreen(),
      const AdminInfraMonitorScreen(),
      const AiChatScreen(launchedFrom: 'platform'),
      const PlatformAnalyticsScreen(initialTab: 0),
      const ApisScreen(),
      const PlatformComplianceScreen(initialTab: 0),
      const PlatformDataBackupsScreen(initialTab: 0),
      const PlatformTicketsScreen(),
      const LookupManagementScreen(),
      const ContactQueriesScreen(),
    ];

    for (final screen in screens) {
      for (final size in [const Size(390, 844), const Size(1280, 660), const Size(1440, 960)]) {
        await pumpViewport(tester, size, screen);
      }
    }
  });

  testWidgets('CommonGrid stable itemKey checkboxes persist across reloads and bulk bar fires', (tester) async {
    var selectedIds = <String>[];
    final items = <Map<String, dynamic>>[
      {'id': '1', 'name': 'Zenith Campus'},
      {'id': '2', 'name': 'Apex Network'},
    ];

    Widget buildGrid(List<Map<String, dynamic>> list) => ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: SizedBox(
                height: 400,
                child: CommonGrid<Map<String, dynamic>>(
                  title: 'Test Partners',
                  items: list,
                  itemKey: (m) => '${m['id']}',
                  enableSelection: true,
                  onSelectionChanged: (sel) =>
                      selectedIds = sel.map((e) => '${e['id']}').toList(),
                  bulkActions: (ctx, sel) => [
                    PlatformPageHeader.primaryButton(
                      onPressed: () {},
                      icon: Icons.check,
                      label: '+ Bulk (${sel.length})',
                    ),
                  ],
                  columns: [
                    CommonGridColumn(
                      label: 'Partner',
                      width: 200,
                      cellBuilder: (m) => Text('${m['name']}'),
                    ),
                  ],
                  mobileCardBuilder: (_, m) => ListTile(title: Text('${m['name']}')),
                ),
              ),
            ),
          ),
        );

    await tester.pumpWidget(buildGrid(items));
    await tester.pump();
    final rowCheckboxes = find.byType(Checkbox);
    expect(rowCheckboxes, findsNWidgets(3)); // header + 2 rows
    await tester.tap(rowCheckboxes.at(1));
    await tester.pump();
    expect(selectedIds, equals(['1']));
    // Verify PlatformPageHeader.primaryButton stripped accidental "+ " prefix to avoid "++"
    expect(find.text('Bulk (1)'), findsOneWidget);
    expect(find.textContaining('++'), findsNothing);

    // Reload with brand new Map instances having same id -> selection preserved!
    await tester.pumpWidget(buildGrid([
      {'id': '1', 'name': 'Zenith Campus Updated'},
      {'id': '2', 'name': 'Apex Network'},
    ]));
    await tester.pump();
    final cbAfterReload = tester.widget<Checkbox>(find.byType(Checkbox).at(1));
    expect(cbAfterReload.value, isTrue);
  });

  testWidgets('AppSearchableDropdown displays searchable popover field', (tester) async {
    String selected = 'partnership';
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (ctx, setS) => Center(
              child: SizedBox(
                width: 240,
                child: AppSearchableDropdown<String>.fromMenuItems(
                  value: selected,
                  pinAllOption: false,
                  items: const [
                    DropdownMenuItem(value: 'partnership', child: Text('EduSHAMIIT B2B Partner')),
                    DropdownMenuItem(value: 'software', child: Text('Custom Software')),
                  ],
                  onChanged: (v) => setS(() => selected = v ?? selected),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('EduSHAMIIT B2B Partner'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byType(TextField), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Custom');
    await tester.pump();
    expect(find.text('Custom Software'), findsOneWidget);
    await tester.tap(find.text('Custom Software').last);
    await tester.pump();
    expect(selected, equals('software'));
  });

  testWidgets('DesktopViewportScale defaults to 1.0 (100%) and supports custom zoom scales', (tester) async {
    const defaultWidget = DesktopViewportScale(child: Text('Scaled Content'));
    expect(defaultWidget.scale, equals(1.0));
    expect(defaultWidget.minDesktopWidth, equals(900.0));
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: defaultWidget)),
    );
    expect(find.text('Scaled Content'), findsOneWidget);

    const customWidget = DesktopViewportScale(scale: 0.75, child: Text('Custom 75%'));
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: customWidget)),
    );
    expect(find.text('Custom 75%'), findsOneWidget);
  });

  test('Invalid credentials 401 never triggers onUnauthorized or logout loop', () async {
    SharedPreferences.setMockInitialValues({});
    _FakeHttpOverrides.recordedPaths.clear();
    int unauthorizedCount = 0;

    final container = ProviderContainer();
    addTearDown(() {
      ApiService().onUnauthorized = null;
      MasterApiService().onUnauthorized = null;
      container.dispose();
    });

    ApiService().onUnauthorized = () {
      unauthorizedCount++;
      container.read(platformAuthProvider.notifier).logout(notifyServer: false);
    };
    MasterApiService().onUnauthorized = () {
      unauthorizedCount++;
      container.read(masterAuthProvider.notifier).logout(notifyServer: false);
    };

    final pOk = await container.read(platformAuthProvider.notifier).login('bad@shamiit.com', 'wrongpass');
    expect(pOk, isFalse);
    expect(container.read(platformAuthProvider).error, contains('Invalid platform credentials'));

    final mOk = await container.read(masterAuthProvider.notifier).login('bad@shamiit.com', 'wrongpass');
    expect(mOk, isFalse);
    expect(container.read(masterAuthProvider).error, contains('Invalid platform credentials'));

    // Even if logout() is invoked explicitly while unauthenticated, it must not call /logout repeatedly.
    await container.read(platformAuthProvider.notifier).logout();
    await container.read(masterAuthProvider.notifier).logout();

    expect(unauthorizedCount, equals(0));
    expect(
      _FakeHttpOverrides.recordedPaths.where((p) => p.contains('/logout')),
      isEmpty,
    );
  });

  testWidgets('CompanyLoginScreen & SharedResetPasswordScreen support single /login and email link password setup', (tester) async {
    SharedPreferences.setMockInitialValues({});
    _FakeHttpOverrides.recordedPaths.clear();
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(home: CompanyLoginScreen()),
      ),
    );
    await tester.pump();
    expect(find.byType(BrandLogoBadge), findsOneWidget);
    expect(find.text('Forgot Password?'), findsOneWidget);
    expect(find.text('Password Login'), findsOneWidget);
    expect(find.text('Email OTP Login'), findsOneWidget);

    await tester.tap(find.text('Email OTP Login'));
    await tester.pump();
    expect(find.text('Send OTP to Email'), findsOneWidget);

    await HttpOverrides.runWithHttpOverrides(() async {
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: buildMasterTheme(brightness: Brightness.light),
            home: const SharedResetPasswordScreen(
              email: 'newadmin@shamiit.com',
              otp: '211533',
              isAdmin: true,
              authApiPrefix: '/auth',
              loginRoute: '/login',
              resetSuccessRoute: '/password-reset-success',
              enforceStrongPassword: true,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        _FakeHttpOverrides.recordedPaths.any((p) => p.endsWith('/api/auth/verify-otp')),
        isTrue,
      );
      expect(find.text('Create New Password'), findsOneWidget);
    }, _FakeHttpOverrides());
  });

  testWidgets('PartnerActivationScreen renders 3-step verification UI cleanly on desktop and mobile', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(home: PartnerActivationScreen()),
      ),
    );
    await tester.pump();
    expect(find.text('Partner Activation'), findsOneWidget);
    expect(find.text('Verify Token'), findsOneWidget);
    expect(find.text('Set Password'), findsOneWidget);
    expect(find.text('Activate Account'), findsOneWidget);
    expect(find.text('Verify Token & Continue'), findsOneWidget);
    expect(find.text('Resend Token'), findsOneWidget);

    tester.view.physicalSize = const Size(390, 844);
    await tester.pump();
    expect(find.text('Verify Token & Continue'), findsOneWidget);
  });

  test('AppConfig branding uses SHAMIIT Cloud and native downloadFile is safe', () {
    expect(AppConfig.appName, equals('SHAMIIT Cloud'));
    expect(() => downloadFile('a,b\n1,2\n', 'test_export.csv'), returnsNormally);
  });

  test('UserAppearanceNotifier syncs custom zoom & horizontal scrollbar preferences and resets on logout', () async {
    SharedPreferences.setMockInitialValues({});
    final container = ProviderContainer();
    addTearDown(container.dispose);

    final notifier = container.read(userAppearanceProvider.notifier);
    await notifier.initialize();
    expect(container.read(userAppearanceProvider).desktopZoomScale, equals(1.0));
    expect(container.read(userAppearanceProvider).hideHorizontalScrollbar, isTrue);

    await notifier.syncFromProfile({
      'preferred_theme': 'Dark',
      'preferred_primary_color': '#853BFF',
      'preferred_zoom_scale': 0.75,
      'preferred_hide_horizontal_scrollbar': false,
    });
    expect(container.read(userAppearanceProvider).desktopZoomScale, equals(0.75));
    expect(container.read(userAppearanceProvider).hideHorizontalScrollbar, isFalse);

    await notifier.setDesktopZoomScale(1.85);
    expect(container.read(userAppearanceProvider).desktopZoomScale, equals(1.5));

    await notifier.resetSessionPreferences();
    expect(container.read(userAppearanceProvider).desktopZoomScale, equals(1.0));
    expect(container.read(userAppearanceProvider).hideHorizontalScrollbar, isTrue);
  });

  testWidgets('EduShamiitScrollBehavior hides horizontal scrollbar visually while keeping horizontal scroll and TabBar stable', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    try {
      final ctrl = ScrollController();
      addTearDown(ctrl.dispose);

      bool showBar = true;
      final hideNotifier = ValueNotifier<bool>(false);
      addTearDown(hideNotifier.dispose);

      await tester.pumpWidget(
        ValueListenableBuilder<bool>(
          valueListenable: hideNotifier,
          builder: (_, hide, __) => MaterialApp(
            scrollBehavior: const EduShamiitScrollBehavior(),
            home: HorizontalScrollbarPreferenceScope(
              hideHorizontalScrollbar: hide,
              child: DefaultTabController(
                length: 6,
                child: Scaffold(
                  body: Builder(
                    builder: (context) {
                      showBar = EduShamiitScrollBehavior.showHorizontalScrollbar(context);
                      return Column(
                        children: [
                          const TabBar(
                            isScrollable: true,
                            tabs: [
                              Tab(text: 'Tab One'),
                              Tab(text: 'Tab Two'),
                              Tab(text: 'Tab Three'),
                              Tab(text: 'Tab Four'),
                              Tab(text: 'Tab Five'),
                              Tab(text: 'Tab Six'),
                            ],
                          ),
                          SizedBox(
                            width: 400,
                            height: 120,
                            child: DesktopHorizontalScrollbar(
                              controller: ctrl,
                              child: SingleChildScrollView(
                                controller: ctrl,
                                scrollDirection: Axis.horizontal,
                                child: const SizedBox(
                                  width: 1600,
                                  height: 100,
                                  child: Text('Wide Table Data'),
                                ),
                              ),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(showBar, isTrue);

      // Dynamically toggle horizontal scrollbar off & back on with live TabBar mounted
      hideNotifier.value = true;
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(showBar, isFalse);

      final hiddenBar = tester.widgetList<Scrollbar>(find.byType(Scrollbar)).last;
      expect(hiddenBar.thickness, equals(0.0));
      expect(hiddenBar.thumbVisibility, isFalse);
      expect(hiddenBar.trackVisibility, isFalse);
      expect(hiddenBar.interactive, isFalse);

      ctrl.jumpTo(300.0);
      await tester.pump();
      expect(ctrl.offset, equals(300.0));

      hideNotifier.value = false;
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(showBar, isTrue);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  test('PublicWebsiteData cleanly separates Store vs External Platform vs Pipeline', () {
    const data = PublicWebsiteData(
      loaded: true,
      products: [
        {
          'product_key': 'apna-school',
          'name': 'Apna School',
          'is_purchasable': true,
          'catalog_group': 'store',
          'tier': 'flagship',
        },
        {
          'product_key': 'offcampuscareer',
          'name': 'Offcampuscareer',
          'is_purchasable': false,
          'catalog_group': 'dedicated_platform',
          'external_url': 'https://offcampuscareer.com',
          'tier': 'flagship',
        },
        {
          'product_key': 'parth-ai',
          'name': 'Parth AI',
          'is_purchasable': false,
          'catalog_group': 'pipeline',
          'tier': 'pipeline',
        },
      ],
      pagesByKey: {
        'home': {
          'page_key': 'home',
          'sections_json': {
            'products_title': 'Custom Products Heading ',
            'cta_banner': {'show': true, 'title': 'Custom CTA '},
          },
        },
      },
      footerSettings: {
        'default_cta_banner': {'show': true, 'button_label': 'Fallback CTA'},
      },
    );

    expect(data.purchasableProducts.map((e) => e['product_key']), ['apna-school']);
    expect(data.dedicatedPlatformProducts.map((e) => e['product_key']), ['offcampuscareer']);
    expect(data.pipelineProducts.map((e) => e['product_key']), ['parth-ai']);
    expect(data.sectionText('home', 'products_title', 'Default'), 'Custom Products Heading');
    expect(data.bannerFor('home')?['title'], 'Custom CTA ');
    expect(data.bannerFor('home')?['button_label'], 'Fallback CTA');
  });

  testWidgets('ShamiitPublicScaffold renders Store nav tab and custom CMS footer', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final notifier = _FixedPublicWebsiteNotifier(
      const PublicWebsiteData(
        loaded: true,
        headerSettings: {
          'brand_name': 'SHAMIIT',
          'show_store_tab': true,
          'cta_label': 'Launch Build',
        },
        footerSettings: {
          'brand_name': 'SHAMIIT',
          'legal_name': 'Shami Innovation and Technologies LLP',
          'quick_links_title': 'Quick Links',
          'quick_links': [
            {'label': 'Custom Footer QLink', 'route': '/solutions'},
          ],
          'product_links_title': 'Platforms & Store',
          'product_links': [
            {'label': 'Offcampuscareer Ext', 'route': 'https://offcampuscareer.com', 'external': true},
          ],
          'legal_links': [
            {'label': 'Custom Privacy Policy', 'route': '/privacy-policy'},
          ],
          'copyright_text': '© 2026 CMS Custom Footer Verified.',
        },
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          publicWebsiteProvider.overrideWith((_) => notifier),
        ],
        child: const MaterialApp(
          home: ShamiitPublicScaffold(
            activeNav: 'store',
            child: SizedBox(height: 120, child: Center(child: Text('Store Body'))),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Store'), findsOneWidget);
    expect(find.text('Products'), findsOneWidget);
    expect(find.text('Launch Build'), findsOneWidget);
    expect(find.text('Custom Footer QLink'), findsOneWidget);
    expect(find.text('Offcampuscareer Ext'), findsOneWidget);
    expect(find.text('Custom Privacy Policy'), findsOneWidget);
    expect(find.text('© 2026 CMS Custom Footer Verified.'), findsOneWidget);
  });

  testWidgets('PublicInfoPageScreen renders Legal TOC, Markdown sections, and Governance Switcher cleanly',
      (tester) async {
    final notifier = _FixedPublicWebsiteNotifier(
      const PublicWebsiteData(
        loaded: true,
        legalDocs: [
          {
            'doc_key': 'app-privacy-policy',
            'slug': 'app-privacy-policy',
            'badge': 'MOBILE APP POLICY',
            'title': 'Mobile Application Privacy Policy',
            'subtitle': 'Google Play & Android privacy framework.',
            'effective_date': '2026',
            'content_md':
                '## 1. Scope & Ownership\n\nPolicy for **SHAMIIT** LLPIN `ABZ-3395`.\n\n- **Privacy:** Protected\n\n## 2. Information We Collect\n\nMinimal diagnostic data only.',
          },
          {
            'doc_key': 'privacy-policy',
            'slug': 'privacy-policy',
            'badge': 'DPDP 2023',
            'title': 'Privacy Policy',
            'subtitle': 'Main corporate privacy policy.',
            'effective_date': '2026',
            'content_md': '## 1. Scope\n\nCorporate DPDP policy.',
          },
        ],
        footerSettings: {
          'email': 'info@shamiit.com',
          'phone': '+91 95484 50539',
          'legal_name': 'Shami Innovation and Technologies LLP',
        },
      ),
    );

    for (final size in [const Size(1440, 960), const Size(390, 844)]) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            publicWebsiteProvider.overrideWith((_) => notifier),
          ],
          child: const MaterialApp(
            home: PublicInfoPageScreen(pageKey: 'app-privacy-policy'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Mobile Application Privacy Policy'), findsWidgets);
      expect(find.text('POLICY CONTENTS'), findsOneWidget);
      expect(find.text('01'), findsOneWidget);
      expect(find.text('02'), findsOneWidget);
      expect(find.text('Scope & Ownership'), findsWidgets);
    }
  });

  testWidgets('FaqPageScreen filters dynamically by CMS categories cleanly', (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final notifier = _FixedPublicWebsiteNotifier(
      const PublicWebsiteData(
        loaded: true,
        pagesByKey: {
          'faq': {
            'page_key': 'faq',
            'hero_title': 'Frequently Asked',
            'hero_highlight': 'Questions',
            'hero_subtitle': 'Dynamic CMS FAQ.',
            'sections_json': {'faq_list_title': 'CMS FAQ Directory'},
          },
        },
        faqs: [
          {
            'faq_key': 'f1',
            'category': 'licensing',
            'question': 'Do Store licenses include lifetime keys?',
            'answer': 'Yes, one-time desktop/single-campus licenses include activation keys.',
          },
          {
            'faq_key': 'f2',
            'category': 'engineering',
            'question': 'Who owns custom software source code?',
            'answer': 'Clients own 100% of custom repository IP upon milestone settlement.',
          },
        ],
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          publicWebsiteProvider.overrideWith((_) => notifier),
        ],
        child: const MaterialApp(home: FaqPageScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Do Store licenses include lifetime keys?'), findsOneWidget);
    expect(find.text('Who owns custom software source code?'), findsOneWidget);

    await tester.tap(find.text('Licensing'));
    await tester.pumpAndSettle();

    expect(find.text('Do Store licenses include lifetime keys?'), findsOneWidget);
    expect(find.text('Who owns custom software source code?'), findsNothing);
  });

  testWidgets('CommonGrid supports server-driven search debounce, filters, sorting, reset, and pagination', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    String lastSearch = '';
    String? lastFilterLabel;
    String? lastFilterVal;
    String? lastSortKey;
    bool? lastSortAsc;
    int lastPage = 0;
    int lastPageSize = 10;
    int resetCalls = 0;

    final rows = List.generate(
      10,
      (i) => {
        'id': 'row-$i',
        'name': 'Org ${i + 1}',
        'status': i.isEven ? 'active' : 'suspended',
      },
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: buildMasterTheme(brightness: Brightness.light),
        home: Scaffold(
          body: SizedBox(
            height: 600,
            child: StatefulBuilder(
              builder: (ctx, setState) => CommonGrid<Map<String, dynamic>>(
                title: 'Server Paged Orgs',
                items: rows,
                totalItemsOverride: 25,
                currentPageOverride: lastPage,
                pageSizeOverride: lastPageSize,
                searchHint: 'Search org...',
                onSearchChanged: (q) => lastSearch = q,
                onFilterChanged: (lbl, val) {
                  lastFilterLabel = lbl;
                  lastFilterVal = val;
                },
                onSortChanged: (_, sortKey, asc) {
                  lastSortKey = sortKey;
                  lastSortAsc = asc;
                },
                onPageChanged: (p) => setState(() => lastPage = p),
                onPageSizeChanged: (ps) => setState(() => lastPageSize = ps),
                onResetFilters: () => resetCalls++,
                filters: [
                  CommonGridFilter<Map<String, dynamic>>(
                    label: 'Status',
                    options: const ['active', 'suspended'],
                    filterFn: (r, opt) => r['status'] == opt,
                  ),
                ],
                columns: [
                  CommonGridColumn(
                    label: 'Name',
                    sortKey: 'name',
                    width: 200,
                    cellBuilder: (r) => Text('${r['name']}'),
                  ),
                  CommonGridColumn(
                    label: 'Status',
                    sortKey: 'status',
                    width: 140,
                    cellBuilder: (r) => Text('${r['status']}'),
                  ),
                ],
                mobileCardBuilder: (_, r) => Text('${r['name']}'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Reset Filters'), findsOneWidget);

    // Search debounce triggers onSearchChanged after 300ms
    await tester.enterText(find.byType(TextField).first, 'apex');
    await tester.pump(const Duration(milliseconds: 350));
    expect(lastSearch, 'apex');
    expect(find.text('Reset Filters (1)'), findsOneWidget);

    // Clicking sortable column header triggers onSortChanged with sortKey
    await tester.tap(find.text('Name'));
    await tester.pumpAndSettle();
    expect(lastSortKey, 'name');
    expect(lastSortAsc, isTrue);
    expect(find.text('Reset Filters (2)'), findsOneWidget);

    // Filter selection triggers onFilterChanged and increments Reset Filters count
    await tester.tap(find.text('Status: All'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('active').last);
    await tester.pumpAndSettle();
    expect(lastFilterLabel, 'Status');
    expect(lastFilterVal, 'active');
    expect(find.text('Reset Filters (3)'), findsOneWidget);

    // Clicking Reset Filters triggers onResetFilters and restores idle label
    await tester.tap(find.text('Reset Filters (3)'));
    await tester.pumpAndSettle();
    expect(resetCalls, 1);
    expect(find.text('Reset Filters'), findsOneWidget);

    // Pagination Next button updates page callback cleanly
    await tester.tap(find.byIcon(Icons.chevron_right_rounded));
    await tester.pumpAndSettle();
    expect(lastPage, 1);
  });

  testWidgets('PlatformIdentityHubScreen renders all filters, sortable headers, and pagination across desktop & mobile without overflow', (tester) async {
    for (final size in [const Size(1440, 900), const Size(390, 844)]) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: buildMasterTheme(brightness: Brightness.light),
            home: const Scaffold(body: PlatformIdentityHubScreen()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Central Identity & Organization Hub'), findsOneWidget);
      expect(find.text('Shami Innovation and Technologies LLP'), findsWidgets);
    }
  });

  testWidgets('TopHeaderGlobalSearchTrigger & Global Search Palette navigate to deep tabs, settings & live DB entities', (tester) async {
    String? navigatedRoute;
    for (final size in [const Size(1440, 900), const Size(390, 844)]) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final testRouter = GoRouter(
        initialLocation: '/platform/dashboard',
        routes: [
          ShellRoute(
            builder: (_, __, child) => PlatformShellScreen(child: child),
            routes: [
              GoRoute(
                path: '/platform/dashboard',
                builder: (_, __) => const Center(child: Text('Body')),
              ),
            ],
          ),
        ],
      );
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp.router(
            theme: buildMasterTheme(brightness: Brightness.light),
            routerConfig: testRouter,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('global_search_header_trigger')), findsOneWidget);
    }

    // Verify Global Search dialog fuzzy filtering + live records + Enter navigation
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: buildMasterTheme(brightness: Brightness.light),
          home: Scaffold(
            body: Builder(
              builder: (ctx) => TopHeaderGlobalSearchTrigger(
                onTap: () => showGlobalSearchPalette(
                  context: ctx,
                  authState: const PlatformAuthState(
                    user: {'id': 'u1', 'is_platform_owner': true},
                    isAuthenticated: true,
                    permissions: {'*'},
                  ),
                  onNavigate: (r) => navigatedRoute = r,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('global_search_header_trigger')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('global_search_dialog_input')), findsOneWidget);

    // Search for deep setting "zoom" -> Desktop Zoom Level Preference (/platform/profile?tab=4)
    await tester.enterText(find.byKey(const Key('global_search_dialog_input')), 'zoom');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Desktop Zoom Level Preference', findRichText: true),
      findsWidgets,
    );
    expect(
      find.textContaining('Apex EduPartners', findRichText: true),
      findsOneWidget,
    ); // live DB match

    // Press Enter (or tap first match) to jump directly to /platform/profile?tab=4
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(navigatedRoute, '/platform/profile?tab=4');
  });

  testWidgets('DeferredScreen awaits new loader on didUpdateWidget even without widget key changes', (tester) async {
    var libALoaded = false;
    var libBLoaded = false;
    final gateB = Completer<void>();

    Future<void> loadA() async {
      libALoaded = true;
    }

    Future<void> loadB() async {
      await gateB.future;
      libBLoaded = true;
    }

    final useB = ValueNotifier<bool>(false);
    addTearDown(useB.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: ValueListenableBuilder<bool>(
          valueListenable: useB,
          builder: (_, isB, __) => DeferredScreen(
            chunkId: isB ? 'chunk_b' : 'chunk_a',
            loader: isB ? loadB : loadA,
            builder: (_) {
              if (!isB) {
                if (!libALoaded) throw StateError('Library A was not loaded');
                return const Text('Screen A Ready');
              }
              if (!libBLoaded) throw StateError('Library B was not loaded');
              return const Text('Screen B Ready');
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Screen A Ready'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Switch DeferredScreen in place to chunk B (simulating ShellRoute NoTransitionPage)
    useB.value = true;
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);

    gateB.complete();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Screen B Ready'), findsOneWidget);
  });

  testWidgets('masterRouterProvider navigates sequentially across all public & /platform/* deferred routes without deferred errors', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    SharedPreferences.setMockInitialValues({
      'platform_auth_token': 'e2e.jwt.token',
      'platform_user_json': jsonEncode({
        'id': 'u-owner-1',
        'email': 'owner@shamiit.com',
        'full_name': 'SHAMIIT Owner',
        'role': 'company_owner',
        'is_platform_owner': true,
        'permissions': ['*'],
      }),
    });

    final container = ProviderContainer();
    addTearDown(container.dispose);

    // Wait for platformAuthProvider restore so /platform/* routes stay unlocked
    await container.read(platformAuthProvider.notifier).ensureRestored();
    final router = container.read(masterRouterProvider);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          theme: buildMasterTheme(brightness: Brightness.light),
          routerConfig: router,
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 250));

    final routesToVisit = <String>[
      '/',
      '/solutions',
      '/products',
      '/store',
      '/industries',
      '/portfolio',
      '/about',
      '/careers',
      '/contact',
      '/book-a-meeting',
      '/start-a-project',
      '/privacy-policy',
      '/faq',
      '/blog',
      '/announcements',
      '/announcements/category/product-launches',
      '/announcements/category/company-updates',
      '/announcements/category/partnerships',
      '/announcements/category/events',
      '/announcements/category/important-notices',
      '/announcements/shamiit-test-slug',
      '/nonexistent-404-route',
      '/platform/dashboard',
      '/platform/contact-queries',
      '/platform/live-chat',
      '/platform/hr/overview',
      '/platform/hr/recruitment',
      '/platform/hr/onboarding',
      '/platform/hr/training',
      '/platform/hr/policies',
      '/platform/finance',
      '/platform/institutes',
      '/platform/domains',
      '/platform/subscriptions',
      '/platform/analytics',
      '/platform/identity',
      '/platform/payment-bridge',
      '/platform/sms-gateway',
      '/platform/website',
      '/platform/system-config',
      '/platform/users',
      '/platform/roles',
      '/platform/audit-logs',
      '/platform/leaderboard?tab=rankings',
      '/platform/profile',
      '/platform/documents',
      '/platform/backups',
      '/platform/compliance/documents',
      '/platform/infra',
      '/platform/apis',
      '/platform/lookups',
      '/platform/announcements',
      '/platform/notifications',
      '/platform/calendar',
      '/platform/messages',
      '/platform/ai-chat',
      '/platform/tickets',
      '/platform/support-sessions',
      '/platform/vault',
      '/platform/work/board',
    ];

    for (final route in routesToVisit) {
      router.go(route);
      await tester.pump(const Duration(milliseconds: 60));
      await tester.pump(const Duration(milliseconds: 120));
      final err = tester.takeException();
      expect(err, isNull, reason: 'Route $route threw exception: $err');
    }

    const aliasExpected = <String, String>{
      '/book-meeting': '/book-a-meeting',
      '/start-project': '/start-a-project',
      '/terms': '/terms-of-service',
      '/privacy': '/privacy-policy',
      '/refund': '/refund-policy',
      '/about-us': '/about',
      '/contact-us': '/contact',
      '/blogs': '/blog',
      '/announcement': '/announcements',
      '/faqs': '/faq',
      // Authenticated router redirects /my-account and /platform/login -> /login -> /platform/dashboard
      '/my-account': '/platform/dashboard',
      '/platform/login': '/platform/dashboard',
      '/platform/forgot-password': '/forgot-password',
      '/platform/reset-password': '/reset-password',
      '/platform/password-reset-success': '/password-reset-success',
      '/category/products': '/products',
      '/category/software-development-it-rd': '/solutions',
      '/category/business': '/blog',
      '/category/research-desk': '/blog',
      '/open-source-stack-for-indian-msmes-building-a-full-digital-backbone-under-%e2%82%b910000-per-month':
          '/open-source-stack-for-indian-msmes-building-a-full-digital-backbone-under-rs-10000-per-month',
      '/open-source-stack-for-indian-msmes-building-a-full-digital-backbone-under-rs-10000-per-month':
          '/open-source-stack-for-indian-msmes-building-a-full-digital-backbone-under-rs-10000-per-month',
    };
    for (final entry in aliasExpected.entries) {
      router.go(entry.key);
      await tester.pump(const Duration(milliseconds: 60));
      await tester.pump(const Duration(milliseconds: 120));
      expect(tester.takeException(), isNull, reason: 'Alias ${entry.key} threw');
      expect(
        router.routeInformationProvider.value.uri.path,
        entry.value,
        reason: 'Alias ${entry.key} should redirect to ${entry.value}',
      );
    }
  });

  testWidgets('TopBarDisplayMenuButton and TopBarShortcutsDialog work in Master top bar', (tester) async {
    double? savedZoom;
    bool? savedHideH;
    String? savedTheme;

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: buildMasterTheme(brightness: Brightness.light),
          home: Scaffold(
            body: Builder(
              builder: (ctx) => Row(
                children: [
                  IconButton(
                    tooltip: 'Keyboard Shortcuts (?)',
                    onPressed: () => showDialog(
                      context: ctx,
                      builder: (_) => const TopBarShortcutsDialog(),
                    ),
                    icon: const Icon(Icons.keyboard_rounded),
                  ),
                  TopBarDisplayMenuButton(
                    onSavePreferences: ({String? themeMode, double? zoomScale, bool? hideHorizontalScrollbar}) async {
                      savedTheme = themeMode ?? savedTheme;
                      savedZoom = zoomScale ?? savedZoom;
                      savedHideH = hideHorizontalScrollbar ?? savedHideH;
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('100%'), findsOneWidget);
    await tester.tap(find.text('100%'));
    await tester.pumpAndSettle();

    expect(find.text('Display & Density Controls'), findsOneWidget);
    await tester.tap(find.text('75%'));
    await tester.pumpAndSettle();
    expect(savedZoom, 0.75);

    final displaySwitch = tester.widget<Switch>(find.byType(Switch));
    expect(displaySwitch.activeThumbColor, Colors.white);
    expect(displaySwitch.activeTrackColor, isNotNull);
    expect(displaySwitch.activeTrackColor, isNot(Colors.white));

    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(savedHideH, isFalse);

    await tester.tap(find.text('Dark'));
    await tester.pumpAndSettle();
    expect(savedTheme, 'Dark');

    await tester.tap(find.byIcon(Icons.close_rounded));
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.keyboard_rounded));
    await tester.pumpAndSettle();
    expect(find.text('Keyboard Shortcuts'), findsOneWidget);
    expect(find.text('Open Global Search & Command Palette'), findsOneWidget);
  });

  testWidgets('PlatformShellScreen top bar renders visible high-contrast Keyboard Shortcuts icon button', (tester) async {
    SharedPreferences.setMockInitialValues({
      'platform_auth_token': 'e2e.jwt.token',
      'platform_user_json': jsonEncode({
        'id': 'u-owner-1',
        'email': 'owner@shamiit.com',
        'full_name': 'SHAMIIT Owner',
        'role': 'company_owner',
        'is_platform_owner': true,
        'permissions': ['*'],
      }),
    });
    for (final brightness in [Brightness.light, Brightness.dark]) {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final container = ProviderContainer();
      addTearDown(container.dispose);
      await container.read(platformAuthProvider.notifier).ensureRestored();

      final testRouter = GoRouter(
        initialLocation: '/platform/institutes/register',
        routes: [
          ShellRoute(
            builder: (_, __, child) => PlatformShellScreen(child: child),
            routes: [
              GoRoute(
                path: '/platform/institutes/register',
                builder: (_, __) => const Center(child: Text('Body')),
              ),
            ],
          ),
        ],
      );

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(
            theme: getStudentTheme(brightness: Brightness.light),
            darkTheme: getStudentTheme(brightness: Brightness.dark),
            themeMode: brightness == Brightness.dark ? ThemeMode.dark : ThemeMode.light,
            routerConfig: testRouter,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final expectedIconColor = brightness == Brightness.dark
          ? const Color(0xFFCBD5E1)
          : const Color(0xFF475569);

      final shortcutFinder = find.descendant(
        of: find.byTooltip('Keyboard Shortcuts (?)'),
        matching: find.byType(Icon),
      );
      expect(shortcutFinder, findsOneWidget);
      final shortcutIcon = tester.widget<Icon>(shortcutFinder);
      expect(shortcutIcon.color, expectedIconColor);

      final chatIcon = tester.widget<Icon>(
        find.descendant(
          of: find.byTooltip('Team Messages'),
          matching: find.byType(Icon),
        ),
      );
      expect(chatIcon.color, expectedIconColor);

      await tester.tap(shortcutFinder);
      await tester.pumpAndSettle();
      expect(find.text('Keyboard Shortcuts'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.close_rounded));
      await tester.pumpAndSettle();
    }
  });
}

class _FixedPublicWebsiteNotifier extends PublicWebsiteNotifier {
  _FixedPublicWebsiteNotifier(PublicWebsiteData initial) : super() {
    state = initial;
  }

  @override
  Future<void> load({bool force = false}) async {}
}
