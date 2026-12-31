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
    _ApprovalsHttpOverrides.calls.add('$method ${url.path}');
    final p = url.path;
    if (p.endsWith('/platform/approvals/pending')) {
      return _ApprovalsFakeResponse(
        200,
        jsonEncode(_ApprovalsHttpOverrides.pendingPayload),
      );
    }
    if (p.contains('/v1-work/items/w-72324/transition')) {
      return _ApprovalsFakeResponse(
        200,
        jsonEncode({'success': true, 'id': 'w-72324'}),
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
        'total': 1,
        'items': [
          {
            'id': 'w-72324',
            'domain': 'work_review',
            'domain_label': 'Work Review',
            'title': 'PLAT-72324 Maths T2',
            'subtitle': 'Awaiting reviewer sign-off',
            'requester_name': 'Naresh Upadhyay',
            'created_at': '2026-12-31T10:00:00Z',
            'action_url': '/platform/work/board?item_id=w-72324',
            'metadata': {'work_scope': 'platform'},
          },
        ],
      },
    };
  });

  tearDown(() {
    ApiService.isPlatformMode = false;
  });

  testWidgets(
      'PlatformApprovalsScreen Inspect navigates to exact action_url and Approve calls compat v1-work transition',
      (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    String? navigatedRoute;

    final router = GoRouter(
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

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('PLAT-72324 Maths T2'), findsOneWidget);
    expect(find.text('Work Review'), findsOneWidget);

    await tester.tap(find.text('Approve'));
    await tester.pumpAndSettle();
    expect(
      _ApprovalsHttpOverrides.calls.any(
        (c) => c == 'POST /api/platform/compat/v1-work/items/w-72324/transition',
      ),
      isTrue,
      reason:
          'Expected compat work transition call, got: ${_ApprovalsHttpOverrides.calls}',
    );
    expect(navigatedRoute, isNull);

    await tester.tap(find.text('Inspect'));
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
}
