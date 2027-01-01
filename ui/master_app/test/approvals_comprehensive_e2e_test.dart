import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:master_shamiit_com/platform/platform_providers.dart';
import 'package:master_shamiit_com/platform/screens/platform_approvals_screen.dart';
import 'package:shamiit_core/shamiit_core.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MasterCompHttpOverrides extends HttpOverrides {
  static final List<String> calls = [];
  static final Map<String, String> bodies = {};
  static Map<String, dynamic> pendingPayload = {};

  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      _MasterCompFakeClient();
}

class _MasterCompFakeClient implements HttpClient {
  @override
  bool autoUncompress = true;

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async =>
      _MasterCompFakeReq(method, url);

  @override
  Future<HttpClientRequest> getUrl(Uri url) => openUrl('GET', url);

  @override
  Future<HttpClientRequest> postUrl(Uri url) => openUrl('POST', url);

  @override
  Future<HttpClientRequest> putUrl(Uri url) => openUrl('PUT', url);

  @override
  Future<HttpClientRequest> patchUrl(Uri url) => openUrl('PATCH', url);

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _MasterCompFakeReq implements HttpClientRequest {
  @override
  final String method;
  final Uri url;
  final _MasterCompHeaders _headers = _MasterCompHeaders();
  final List<int> _bodyBytes = [];

  _MasterCompFakeReq(this.method, this.url);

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
      return _MasterCompResp(404, '');
    }
    final key = '$method ${url.path}';
    _MasterCompHttpOverrides.calls.add(key);
    _MasterCompHttpOverrides.bodies[key] = utf8.decode(_bodyBytes);
    if (url.path.endsWith('/platform/approvals/pending')) {
      return _MasterCompResp(
        200,
        jsonEncode(_MasterCompHttpOverrides.pendingPayload),
      );
    }
    return _MasterCompResp(200, jsonEncode({'success': true, 'data': {}}));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _MasterCompHeaders implements HttpHeaders {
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

class _MasterCompResp extends Stream<List<int>> implements HttpClientResponse {
  @override
  final int statusCode;
  final List<int> _bytes;
  final _MasterCompHeaders _headers = _MasterCompHeaders()
    ..set('content-type', 'application/json; charset=utf-8');

  _MasterCompResp(this.statusCode, String body) : _bytes = utf8.encode(body);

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

class _FakeMasterPlatformAuth extends PlatformAuthNotifier {
  _FakeMasterPlatformAuth(PlatformAuthState initial) {
    state = initial;
  }

  @override
  Future<void> restore() async {}
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
    HttpOverrides.global = _MasterCompHttpOverrides();
    SharedPreferences.setMockInitialValues({});
    MasterConfig.setBaseUrlForTest('http://localhost:9080');
  });

  setUp(() async {
    AppConfig.configureForTesting(
      useLiveApi: false,
      webSameOrigin: 'http://localhost:9080',
    );
    _MasterCompHttpOverrides.calls.clear();
    _MasterCompHttpOverrides.bodies.clear();
    ApiService.isPlatformMode = true;
    SharedPreferences.setMockInitialValues({
      'platform_auth_token': 'tok-master-e2e',
      'platform_user_json': jsonEncode({
        'id': 'u-owner-1',
        'email': 'owner@shamiit.com',
        'role': 'company_owner',
        'is_platform_owner': true,
        'permissions': ['*'],
      }),
    });
    await CacheService().init();
  });

  tearDown(() {
    ApiService.isPlatformMode = false;
  });

  test('PlatformRbacHelper enforces /platform/space-booking route permission', () {
    expect(
      PlatformRbacHelper.canAccessRoute(
        '/platform/space-booking',
        permissions: {'platform.offices.tab.booking.view'},
      ),
      isTrue,
    );
    expect(
      PlatformRbacHelper.canAccessRoute(
        '/platform/space-booking',
        permissions: {'platform.dashboard.read'},
      ),
      isFalse,
    );
  });

  testWidgets(
      'Master PlatformApprovalsScreen renders all new governance domains and dispatches exact approval endpoints',
      (tester) async {
    _MasterCompHttpOverrides.pendingPayload = {
      'success': true,
      'data': {
        'total': 5,
        'items': [
          {
            'id': 'mq-1',
            'domain': 'message_queue_approval',
            'title': 'Broadcast: Annual Fee Reminder',
            'subtitle': 'EMAIL • 1250 recipients',
            'requester_name': 'Comms Lead',
            'priority': 'high',
            'created_at': '2027-01-01T08:00:00Z',
          },
          {
            'id': 'off-1',
            'domain': 'recruitment_offer',
            'title': 'Offer Letter: Senior Engineer',
            'subtitle': 'INR 24,00,000 CTC',
            'requester_name': 'HR Lead',
            'priority': 'high',
            'created_at': '2027-01-01T07:00:00Z',
          },
          {
            'id': 'bc-1',
            'domain': 'blog_comment',
            'title': 'Comment on NEP 2026 Post',
            'subtitle': 'By Dr. Verma',
            'requester_name': 'Reader',
            'priority': 'normal',
            'created_at': '2027-01-01T06:00:00Z',
          },
          {
            'id': 'mc-1',
            'domain': 'maintenance_cost',
            'title': 'HVAC Chiller Replacement',
            'subtitle': 'INR 45,000',
            'requester_name': 'Facility Mgr',
            'priority': 'high',
            'created_at': '2027-01-01T05:00:00Z',
          },
          {
            'id': 'sa-1',
            'domain': 'salary_advance',
            'title': 'Salary Advance: R. Sharma',
            'subtitle': 'INR 20,000',
            'requester_name': 'R. Sharma',
            'priority': 'normal',
            'created_at': '2027-01-01T04:00:00Z',
          },
        ],
      },
    };

    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          platformAuthProvider.overrideWith(
            (_) => _FakeMasterPlatformAuth(
              PlatformAuthState(
                isAuthenticated: true,
                isPlatformOwner: true,
                permissions: const {'*'},
                user: const {
                  'id': 'u-owner-1',
                  'email': 'owner@shamiit.com',
                  'role': 'company_owner',
                  'is_platform_owner': true,
                },
              ),
            ),
          ),
        ],
        child: const MaterialApp(
          home: PlatformApprovalsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Broadcast: Annual Fee Reminder'), findsOneWidget);
    expect(find.text('Offer Letter: Senior Engineer'), findsOneWidget);
    expect(find.text('HVAC Chiller Replacement'), findsOneWidget);
    expect(find.text('Salary Advance: R. Sharma'), findsOneWidget);

    // Approve first item (Message Queue Broadcast)
    await tester.tap(find.text('Approve').first);
    await tester.pumpAndSettle();
    expect(
      _MasterCompHttpOverrides.calls.contains(
        'POST /api/announcements/message-queue/mq-1/approve',
      ),
      isTrue,
      reason: 'Calls were: ${_MasterCompHttpOverrides.calls}',
    );
  });
}
