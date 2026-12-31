import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:master_shamiit_com/platform/screens/platform_approvals_screen.dart';
import 'package:master_shamiit_com/platform/screens/platform_data_backups_screen.dart';
import 'package:master_shamiit_com/platform/screens/platform_partner_management_screen.dart';
import 'package:master_shamiit_com/screens/finance/finance_suite_screen.dart';
import 'package:shamiit_core/screens/campus/widgets/space_booking/space_booking_tab_view.dart';
import 'package:shamiit_core/shamiit_core.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _ApprovalsHttpOverrides extends HttpOverrides {
  static final List<String> calls = [];
  static final Map<String, String> bodies = {};
  static Map<String, dynamic> pendingPayload = {};

  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      _ApprovalsFakeHttpClient();
}

class _ApprovalsFakeHttpClient implements HttpClient {
  @override
  bool autoUncompress = true;

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async =>
      _ApprovalsFakeRequest(method, url);

  @override
  Future<HttpClientRequest> getUrl(Uri url) => openUrl('GET', url);

  @override
  Future<HttpClientRequest> postUrl(Uri url) => openUrl('POST', url);

  @override
  Future<HttpClientRequest> putUrl(Uri url) => openUrl('PUT', url);

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _ApprovalsFakeRequest implements HttpClientRequest {
  @override
  final String method;
  final Uri url;
  final _ApprovalsFakeHeaders _headers = _ApprovalsFakeHeaders();
  final List<int> _bodyBytes = [];

  _ApprovalsFakeRequest(this.method, this.url);

  @override
  Encoding encoding = utf8;

  @override
  HttpHeaders get headers => _headers;

  @override
  void add(List<int> data) => _bodyBytes.addAll(data);

  @override
  Future<void> addStream(Stream<List<int>> stream) async {
    await for (final chunk in stream) {
      _bodyBytes.addAll(chunk);
    }
  }

  @override
  void write(Object? object) {
    if (object != null) _bodyBytes.addAll(utf8.encode(object.toString()));
  }

  @override
  Future<HttpClientResponse> close() async {
    if (url.host != 'localhost' && url.host != '127.0.0.1') {
      return _ApprovalsFakeResponse(404, '');
    }
    final key = '$method ${url.path}';
    _ApprovalsHttpOverrides.calls.add(key);
    _ApprovalsHttpOverrides.bodies[key] = utf8.decode(_bodyBytes);
    final p = url.path;
    if (p.endsWith('/platform/approvals/pending')) {
      return _ApprovalsFakeResponse(
        200,
        jsonEncode(_ApprovalsHttpOverrides.pendingPayload),
      );
    }
    return _ApprovalsFakeResponse(200, jsonEncode({'success': true}));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _ApprovalsFakeHeaders implements HttpHeaders {
  final Map<String, List<String>> _map = {};

  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {
    _map[name.toLowerCase()] = [value.toString()];
  }

  @override
  void add(String name, Object value, {bool preserveHeaderCase = false}) {
    _map.putIfAbsent(name.toLowerCase(), () => []).add(value.toString());
  }

  @override
  String? value(String name) => _map[name.toLowerCase()]?.firstOrNull;

  @override
  void forEach(void Function(String name, List<String> values) action) {
    _map.forEach(action);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _ApprovalsFakeResponse extends Stream<List<int>>
    implements HttpClientResponse {
  @override
  final int statusCode;
  final List<int> _bytes;
  final _ApprovalsFakeHeaders _headers = _ApprovalsFakeHeaders()
    ..set('content-type', 'application/json; charset=utf-8');

  _ApprovalsFakeResponse(this.statusCode, String body)
      : _bytes = utf8.encode(body);

  @override
  HttpHeaders get headers => _headers;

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
    HttpOverrides.global = _ApprovalsHttpOverrides();
    SharedPreferences.setMockInitialValues({});
    MasterConfig.setBaseUrlForTest('http://localhost:9080');
  });

  setUp(() {
    AppConfig.configureForTesting(
      useLiveApi: false,
      webSameOrigin: 'http://localhost:9080',
    );
    _ApprovalsHttpOverrides.calls.clear();
    _ApprovalsHttpOverrides.bodies.clear();
    ApiService.isPlatformMode = true;
    SharedPreferences.setMockInitialValues({
      'platform_auth_token': 'tok-test',
      'platform_user_json': jsonEncode({
        'id': 'u-owner-1',
        'email': 'owner@shamiit.com',
        'role': 'company_owner',
        'is_platform_owner': true,
        'permissions': ['*'],
      }),
    });
    _ApprovalsHttpOverrides.pendingPayload = {
      'success': true,
      'data': {
        'total': 3,
        'items': [
          {
            'id': 'w-72324',
            'domain': 'work_review',
            'domain_label': 'Work Review',
            'title': 'PLAT-72324 Maths T2',
            'subtitle': 'Awaiting reviewer sign-off',
            'requester_name': 'Naresh Upadhyay',
            'priority': 'high',
            'created_at': '2026-12-31T10:00:00Z',
            'action_url': '/platform/work/board?item_id=w-72324',
            'metadata': {'work_scope': 'platform'},
          },
          {
            'id': 'sch-1',
            'domain': 'schedule_approval',
            'domain_label': 'Schedule Approval',
            'title': 'Q1 Townhall Sync',
            'subtitle': 'Meeting • 2027-01-05 11:00',
            'requester_name': 'Aarav Verma',
            'priority': 'normal',
            'institute_id': 'inst-1',
            'created_at': '2026-12-31T09:00:00Z',
            'action_url': '/platform/calendar?event_id=sch-1',
          },
          {
            'id': 'ms-1',
            'domain': 'xp_goal_milestone',
            'domain_label': 'Goal Milestone',
            'title': 'Ship V2 Release Milestone',
            'subtitle': 'Reward: +150 XP • Awaiting approval',
            'requester_name': 'Saksham',
            'priority': 'normal',
            'institute_id': 'inst-1',
            'created_at': '2026-12-31T08:00:00Z',
            'action_url': '/platform/leaderboard?tab=3',
            'metadata': {'goal_id': 'goal-1', 'milestone_id': 'ms-1'},
          },
        ],
      },
    };
  });

  tearDown(() {
    ApiService.isPlatformMode = false;
  });

  testWidgets(
      'PlatformApprovalsScreen supports responsive List & Grid views on mobile/tablet/desktop and dispatches exact decisions & Inspect deep links',
      (tester) async {
    Future<void> pumpAtSize(Size size, GoRouter router) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      await tester.pumpWidget(
        ProviderScope(child: MaterialApp.router(routerConfig: router)),
      );
      await tester.pumpAndSettle();
    }

    addTearDown(tester.view.resetPhysicalSize);

    String? navigatedRoute;
    GoRouter buildRouter() => GoRouter(
          initialLocation: '/platform/approvals',
          routes: [
            GoRoute(
              path: '/platform/approvals',
              builder: (_, __) => const PlatformApprovalsScreen(),
            ),
            GoRoute(
              path: '/platform/work/board',
              builder: (_, state) {
                navigatedRoute = state.uri.toString();
                return Scaffold(
                  body: Text('WORK_ITEM:${state.uri.queryParameters['item_id']}'),
                );
              },
            ),
            GoRoute(
              path: '/platform/dashboard',
              builder: (_, __) {
                navigatedRoute = '/platform/dashboard';
                return const Scaffold(body: Text('WRONG_DASHBOARD'));
              },
            ),
          ],
        );

    // 1. Desktop (1440x900) - List -> Grid toggle -> Filter -> Approve Work Review -> Reject Milestone
    await pumpAtSize(const Size(1440, 900), buildRouter());
    expect(find.text('PLAT-72324 Maths T2'), findsOneWidget);
    expect(find.text('Q1 Townhall Sync'), findsOneWidget);
    expect(find.text('Ship V2 Release Milestone'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('approvals_view_toggle_grid')));
    await tester.pumpAndSettle();
    expect(find.text('PLAT-72324 Maths T2'), findsOneWidget);
    expect(find.text('HIGH'), findsOneWidget);

    // 2. Tablet (768x1024) Grid view renders cleanly without overflow
    await pumpAtSize(const Size(768, 1024), buildRouter());
    expect(find.text('PLAT-72324 Maths T2'), findsOneWidget);

    // 3. Mobile (390x844) List & Grid view render cleanly without horizontal overflow
    await pumpAtSize(const Size(390, 844), buildRouter());
    expect(find.text('PLAT-72324 Maths T2'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('approvals_view_toggle_grid')));
    await tester.pumpAndSettle();
    expect(find.text('Ship V2 Release Milestone'), findsOneWidget);

    // Switch back to List and verify Approve + Reject + Inspect actions on Desktop
    await pumpAtSize(const Size(1440, 900), buildRouter());

    await tester.tap(find.text('Approve').first);
    await tester.pumpAndSettle();
    expect(
      _ApprovalsHttpOverrides.calls.any(
        (c) => c == 'POST /api/platform/compat/v1-work/items/w-72324/transition',
      ),
      isTrue,
      reason: 'Expected compat work transition, got: ${_ApprovalsHttpOverrides.calls}',
    );
    expect(navigatedRoute, isNull);

    // Reject Schedule Approval (2nd item) -> hits /api/platform/compat/schedules/sch-1/decision
    await tester.tap(find.text('Reject').at(1));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'Reschedule to next week');
    await tester.tap(find.text('Reject').last);
    await tester.pumpAndSettle();
    expect(
      _ApprovalsHttpOverrides.calls.any(
        (c) => c == 'POST /api/platform/compat/schedules/sch-1/decision',
      ),
      isTrue,
    );

    // Reject Milestone (3rd item) -> hits /api/v1/xp/goals/goal-1/milestones/ms-1/reject
    await tester.tap(find.text('Reject').at(2));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'Needs evidence attachment');
    await tester.tap(find.text('Reject').last);
    await tester.pumpAndSettle();
    expect(
      _ApprovalsHttpOverrides.calls.any(
        (c) => c == 'POST /api/v1/xp/goals/goal-1/milestones/ms-1/reject',
      ),
      isTrue,
    );

    // Inspect Work Review item -> exact deep link
    await tester.tap(find.text('Inspect').first);
    await tester.pumpAndSettle();
    expect(navigatedRoute, '/platform/work/board?item_id=w-72324');
    expect(find.text('WORK_ITEM:w-72324'), findsOneWidget);
  });

  test(
      'Deep-link screen constructors accept item/voucher/booking/request/kyc IDs and parseXpTabIndex maps approvals',
      () {
    const work = WorkManagementScreen(initialTabIndex: 0, initialItemId: 'wi-1');
    const fin = FinanceSuiteScreen(initialTab: 4, initialVoucherId: 'vo-1');
    const campus =
        CampusManagementScreen(initialTab: 2, initialBookingId: 'bk-1');
    const space = SpaceBookingTabView(initialBookingId: 'bk-1');
    const mod = ModuleToggleScreen(initialTab: 3, initialRequestId: 'mr-1');
    const dpdp =
        PlatformDataBackupsScreen(initialTab: 2, initialRequestId: 'dr-1');
    const hub =
        PlatformPartnerManagementScreen(initialTab: 2, initialKycId: 'kyc-1');

    expect(work.initialItemId, 'wi-1');
    expect(fin.initialVoucherId, 'vo-1');
    expect(campus.initialBookingId, 'bk-1');
    expect(space.initialBookingId, 'bk-1');
    expect(mod.initialRequestId, 'mr-1');
    expect(dpdp.initialRequestId, 'dr-1');
    expect(hub.initialKycId, 'kyc-1');
    expect(parseXpTabIndex('approvals'), 7);
  });

  testWidgets(
      'PlatformApprovalsScreen KPI cards, CommonGrid pagination/sort/filters, Card Grid & Bulk Approve work across breakpoints',
      (tester) async {
    Future<void> pumpInbox(Size size) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(
            home: PlatformApprovalsScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> tapVisible(Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.pumpAndSettle();
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    addTearDown(tester.view.resetPhysicalSize);

    final nowUtc = DateTime.now().toUtc();
    _ApprovalsHttpOverrides.pendingPayload = {
      'success': true,
      'data': {
        'total': 12,
        'items': List.generate(12, (idx) {
          final n = idx + 1;
          final isUrgent = idx < 4;
          final isAging = idx >= 8;
          final dt = isAging
              ? nowUtc.subtract(const Duration(days: 6))
              : nowUtc.subtract(Duration(hours: idx + 1));
          return {
            'id': 'wrk-$n',
            'domain': 'work_review',
            'domain_label': 'Work Review',
            'title': 'REQ-${n.toString().padLeft(2, '0')}: Work Review Item',
            'subtitle': 'Automated verification batch #$n',
            'requester_name': 'Reviewer $n',
            'priority': isUrgent ? 'high' : 'normal',
            'status': 'Pending',
            'created_at': dt.toIso8601String(),
            'metadata': {'work_scope': 'platform'},
          };
        }),
      },
    };

    await pumpInbox(const Size(1440, 900));

    // KPI strip cards present with accurate counts
    expect(find.text('Total Pending'), findsOneWidget);
    expect(find.text('Urgent Priority'), findsOneWidget);
    expect(find.text('Recent (48h)'), findsOneWidget);
    expect(find.text('Aging (> 3 Days)'), findsOneWidget);
    expect(find.text('12'), findsOneWidget);
    expect(find.text('4'), findsAtLeastNWidgets(2)); // urgent=4, aging=4
    expect(find.text('8'), findsOneWidget); // recent 48h=8

    // CommonGrid pagination page 1 -> page 2 -> page 1
    expect(find.text('Approval Queue (12)'), findsOneWidget);
    expect(find.text('Showing 1–10 of 12 items'), findsOneWidget);
    expect(find.text('REQ-01: Work Review Item'), findsOneWidget);
    expect(find.text('REQ-11: Work Review Item'), findsNothing);

    await tapVisible(find.byTooltip('Next page').first);
    expect(find.text('Showing 11–12 of 12 items'), findsOneWidget);
    expect(find.text('REQ-11: Work Review Item'), findsOneWidget);
    expect(find.text('REQ-12: Work Review Item'), findsOneWidget);

    await tapVisible(find.byTooltip('First page').first);
    expect(find.text('Showing 1–10 of 12 items'), findsOneWidget);

    // Click Urgent Priority KPI -> filters down to 4 items; tap again to reset
    await tapVisible(find.text('Urgent Priority'));
    expect(find.text('Approval Queue (4)'), findsOneWidget);
    expect(find.text('Showing 1–4 of 4 items'), findsOneWidget);
    expect(find.text('REQ-05: Work Review Item'), findsNothing);

    await tapVisible(find.text('Urgent Priority'));
    expect(find.text('Approval Queue (12)'), findsOneWidget);

    // Column sort on Request & Reference (ascending then descending -> puts REQ-12 first)
    await tapVisible(find.text('Request & Reference'));
    await tapVisible(find.text('Request & Reference'));
    expect(find.text('REQ-12: Work Review Item'), findsOneWidget);

    // Reset Filters restores default sort order
    await tapVisible(find.textContaining('Reset Filters').first);
    expect(find.text('REQ-01: Work Review Item'), findsOneWidget);

    // Switch to Grid View & verify AppPaginationBar + Priority filter + Select Page Bulk Approve
    await tapVisible(find.byKey(const ValueKey('approvals_view_toggle_grid')));
    expect(find.text('Showing 1–10 of 12 items'), findsOneWidget);
    expect(find.text('Select Page'), findsOneWidget);

    await tapVisible(find.byTooltip('Next page').first);
    expect(find.text('Showing 11–12 of 12 items'), findsOneWidget);
    expect(find.text('REQ-11: Work Review Item'), findsOneWidget);

    await tapVisible(find.text('Select Page'));
    expect(find.text('Approve Selected (2)'), findsOneWidget);
    expect(find.text('Reject Selected (2)'), findsOneWidget);

    await tapVisible(find.text('Approve Selected (2)'));
    expect(
      _ApprovalsHttpOverrides.calls
          .any((c) => c == 'POST /api/platform/compat/v1-work/items/wrk-11/transition'),
      isTrue,
    );
    expect(
      _ApprovalsHttpOverrides.calls
          .any((c) => c == 'POST /api/platform/compat/v1-work/items/wrk-12/transition'),
      isTrue,
    );

    // Responsive check at tablet & mobile sizes with 12 items
    await pumpInbox(const Size(768, 1024));
    await pumpInbox(const Size(390, 844));
    expect(find.text('Total Pending'), findsOneWidget);
  });
}
