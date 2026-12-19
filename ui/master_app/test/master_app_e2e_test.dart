import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shamiit_core/shamiit_core.dart';
import 'package:master_shamiit_com/app_router.dart';
import 'package:master_shamiit_com/main.dart';
import 'package:master_shamiit_com/platform/platform_providers.dart';
import 'package:master_shamiit_com/screens/auth/company_login_screen.dart';
import 'package:master_shamiit_com/screens/auth/partner_activation_screen.dart';
import 'package:master_shamiit_com/platform/screens/platform_login_screen.dart';
import 'package:master_shamiit_com/platform/screens/platform_analytics_screen.dart';
import 'package:master_shamiit_com/platform/screens/platform_compliance_screen.dart';
import 'package:master_shamiit_com/platform/screens/platform_dashboard_screen.dart';
import 'package:master_shamiit_com/platform/screens/platform_data_backups_screen.dart';
import 'package:master_shamiit_com/platform/screens/platform_domains_screen.dart';
import 'package:master_shamiit_com/platform/screens/platform_institute_register_screen.dart';
import 'package:master_shamiit_com/platform/screens/platform_institutes_screen.dart';
import 'package:master_shamiit_com/platform/screens/platform_subscriptions_screen.dart';
import 'package:master_shamiit_com/platform/screens/platform_support_sessions_screen.dart';
import 'package:master_shamiit_com/platform/screens/platform_tickets_screen.dart';
import 'package:master_shamiit_com/admin/tickets/contact_queries_screen.dart';
import 'package:master_shamiit_com/screens/public/company_home_screen.dart';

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

  testWidgets('DesktopViewportScale preserves responsive scaling wrapper defaults', (tester) async {
    const widget = DesktopViewportScale(child: Text('Scaled Content'));
    expect(widget.scale, equals(0.75));
    expect(widget.minDesktopWidth, equals(900.0));
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: widget)),
    );
    expect(find.text('Scaled Content'), findsOneWidget);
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

  testWidgets('CompanyLoginScreen & PlatformLoginScreen expose logo, Forgot Password, and Email OTP login tab', (tester) async {
    SharedPreferences.setMockInitialValues({});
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

    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(home: PlatformLoginScreen()),
      ),
    );
    await tester.pump();
    expect(find.byType(BrandLogoBadge), findsOneWidget);
    expect(find.text('Forgot Password?'), findsOneWidget);
    await tester.tap(find.text('Email OTP Login'));
    await tester.pump();
    expect(find.text('Send OTP to Email'), findsOneWidget);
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
}
