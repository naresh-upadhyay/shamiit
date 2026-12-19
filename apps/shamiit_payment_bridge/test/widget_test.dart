import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shamiit_payment_bridge/screens/main_navigation_shell.dart';
import 'package:shamiit_payment_bridge/core/constants.dart';

class _TestBridgeHttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) => _FakeHttpClient();
}

class _FakeHttpClient implements HttpClient {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
  @override
  bool autoUncompress = true;
  @override
  Duration? connectionTimeout;
  @override
  Duration idleTimeout = const Duration(seconds: 15);
  @override
  int? maxConnectionsPerHost;
  @override
  String? userAgent;
  @override
  Future<HttpClientRequest> getUrl(Uri url) async => _FakeRequest(url);
  @override
  Future<HttpClientRequest> postUrl(Uri url) async => _FakeRequest(url);
  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async => _FakeRequest(url);
}

class _FakeRequest implements HttpClientRequest {
  final Uri uri;
  _FakeRequest(this.uri);
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
  @override
  final HttpHeaders headers = _FakeHeaders();
  @override
  bool followRedirects = true;
  @override
  int maxRedirects = 5;
  @override
  bool persistentConnection = true;
  @override
  Encoding encoding = utf8;
  @override
  Future<void> addStream(Stream<List<int>> stream) => stream.drain<void>();
  @override
  Future<HttpClientResponse> close() async {
    final path = uri.path;
    String body = '{}';
    if (path.endsWith('/dashboard')) {
      body = json.encode({
        'app_name': 'SHAMIIT Payment Bridge',
        'running_status': 'Running',
        'payment_listener_active': true,
        'metrics': {'notifications_today': 2, 'matched_payments': 1, 'unmatched_payments': 1},
        'system_status': {'notification_access': 'Granted', 'monitored_upi_apps': '4 Apps'},
        'today_activity': [],
      });
    } else if (path.contains('/analytics/')) {
      body = json.encode({'timeframe': 'today', 'matched_count': 0, 'total_amount_paise': 0, 'series': [], 'app_breakdown': []});
    } else if (path.endsWith('/notifications')) {
      body = json.encode({'notifications': []});
    } else if (path.endsWith('/transactions')) {
      body = json.encode({'transactions': []});
    } else if (path.endsWith('/settings')) {
      body = json.encode({'sync_interval_seconds': 30, 'retry_interval_seconds': 60, 'duplicate_detection_window_minutes': 5, 'auto_start_on_boot': true});
    }
    return _FakeResponse(utf8.encode(body));
  }
}

class _FakeHeaders implements HttpHeaders {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {}
  @override
  void add(String name, Object value, {bool preserveHeaderCase = false}) {}
  @override
  void forEach(void Function(String name, List<String> values) action) {}
}

class _FakeResponse extends Stream<List<int>> implements HttpClientResponse {
  final List<int> _bytes;
  _FakeResponse(this._bytes);
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
  @override
  int get statusCode => 200;
  @override
  int get contentLength => _bytes.length;
  @override
  HttpClientResponseCompressionState get compressionState => HttpClientResponseCompressionState.notCompressed;
  @override
  HttpHeaders get headers => _FakeHeaders();
  @override
  bool get isRedirect => false;
  @override
  List<RedirectInfo> get redirects => const [];
  @override
  bool get persistentConnection => false;
  @override
  String get reasonPhrase => 'OK';
  @override
  StreamSubscription<List<int>> listen(void Function(List<int> event)? onData, {Function? onError, void Function()? onDone, bool? cancelOnError}) {
    return Stream<List<int>>.fromIterable([_bytes]).listen(onData, onError: onError, onDone: onDone, cancelOnError: cancelOnError);
  }
}

void main() {
  setUpAll(() {
    HttpOverrides.global = _TestBridgeHttpOverrides();
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({
      AppConstants.prefsIsLoggedInKey: true,
      AppConstants.prefsUserTokenKey: 'mock_token',
      AppConstants.prefsOrgIdKey: '11111111-1111-1111-1111-111111111111',
      AppConstants.prefsInstituteIdKey: '11111111-1111-1111-1111-111111111111',
      AppConstants.prefsInstitutionKey: 'SHAMIIT Cloud',
      AppConstants.prefsDeviceIdKey: 'PB-DEV-WEB001',
    });
  });

  testWidgets('SHAMIIT Payment Bridge smoke & dashboard rendering test',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    await tester.pumpWidget(const MaterialApp(home: MainNavigationShell()));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));

    // Verify Brand Title & Running badge
    expect(find.text('SHAMIIT'), findsOneWidget);
    expect(find.text('Payment Bridge'), findsOneWidget);
    expect(find.text('Running'), findsOneWidget);

    // Verify Analytics Card & Bottom Navigation items
    expect(find.text('Matched Payments Trend'), findsOneWidget);
    expect(find.text('Dashboard'), findsOneWidget);
    expect(find.text('Insights'), findsOneWidget);
    expect(find.text('Alerts'), findsOneWidget);
    expect(find.byIcon(Icons.receipt_long_outlined), findsOneWidget);
  });

  testWidgets('Navigation across bottom tabs test',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    await tester.pumpWidget(const MaterialApp(home: MainNavigationShell()));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));

    await tester.tap(find.byIcon(Icons.settings_outlined).first);
    await tester.pumpAndSettle();

    expect(find.text('Notification Listener'), findsOneWidget);
    expect(find.text('Monitored UPI Applications'), findsOneWidget);
    expect(find.text('Backend Configuration'), findsOneWidget);
    expect(find.text('Processing Settings'), findsOneWidget);
  });

  testWidgets('Bottom tabs switch cleanly', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    await tester.pumpWidget(const MaterialApp(home: MainNavigationShell()));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));

    await tester.tap(find.text('Alerts'));
    await tester.pump(const Duration(milliseconds: 400));

    await tester.tap(find.byIcon(Icons.receipt_long_outlined));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Transactions'), findsWidgets);
  });
}
