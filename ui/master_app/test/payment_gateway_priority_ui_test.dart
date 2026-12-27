import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shamiit_core/shamiit_core.dart';
import 'package:master_shamiit_com/platform/screens/platform_config_screen.dart';

class _GwHttpOverrides extends HttpOverrides {
  static final List<String> calls = [];

  @override
  HttpClient createHttpClient(SecurityContext? context) => _GwFakeHttpClient();
}

class _GwFakeHttpClient implements HttpClient {
  @override
  bool autoUncompress = true;

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async =>
      _GwFakeRequest(method, url);

  @override
  Future<HttpClientRequest> getUrl(Uri url) => openUrl('GET', url);

  @override
  Future<HttpClientRequest> postUrl(Uri url) => openUrl('POST', url);

  @override
  Future<HttpClientRequest> putUrl(Uri url) => openUrl('PUT', url);

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _GwFakeRequest implements HttpClientRequest {
  final String method;
  final Uri url;
  final _GwFakeHeaders _headers = _GwFakeHeaders();
  final List<int> _bodyBytes = [];

  _GwFakeRequest(this.method, this.url);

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
      return _GwFakeResponse(404, '');
    }
    _GwHttpOverrides.calls.add('$method ${url.path}');
    Map<String, dynamic> payload = {'success': true, 'data': {}};
    final p = url.path;
    if (p.endsWith('/platform/config/payment_gateway/overview')) {
      payload = {
        'success': true,
        'data': {
          'primary_provider': 'RAZORPAY',
          'priority_order': ['RAZORPAY', 'ZOHO_PAYMENTS'],
          'failover_enabled': true,
          'allow_customer_gateway_choice': true,
          'active_primary': 'RAZORPAY',
          'razorpay_configured': false,
          'zoho_configured': false,
          'zoho_widget_ready': true,
          'ordered_gateways': [
            {
              'provider': 'RAZORPAY',
              'label': 'Razorpay & Smart Collect',
              'enabled': true,
              'priority': 1,
              'configured': false,
              'mode': 'test',
              'vault_keys': {
                'RAZORPAY_KEY_ID': false,
                'RAZORPAY_SECRET': false,
                'RAZORPAY_WEBHOOK_SECRET': false,
              },
            },
            {
              'provider': 'ZOHO_PAYMENTS',
              'label': 'Zoho Payments',
              'enabled': true,
              'priority': 2,
              'configured': false,
              'widget_ready': true,
              'mode': 'sandbox',
              'domain': 'IN',
              'account_id': '60102575114',
              'vault_keys': {
                'ZOHO_PAYMENTS_ACCOUNT_ID': true,
                'ZOHO_PAYMENTS_API_KEY': true,
                'ZOHO_PAYMENTS_SIGNING_KEY': true,
                'ZOHO_PAYMENTS_CLIENT_ID': false,
                'ZOHO_PAYMENTS_CLIENT_SECRET': false,
                'ZOHO_PAYMENTS_REFRESH_TOKEN': false,
              },
            },
          ],
        },
      };
    } else if (p.contains('lookup')) {
      payload = {'success': true, 'data': []};
    } else if (p.endsWith('/platform/config')) {
      payload = {
        'success': true,
        'data': {
          'settings': [
            {
              'setting_key': 'payment_gateway',
              'version': 3,
              'secret_masked_fields': [],
              'value_json': {
                'provider': 'RAZORPAY',
                'priority_order': ['RAZORPAY', 'ZOHO_PAYMENTS'],
                'failover_enabled': true,
                'allow_customer_gateway_choice': true,
                'mode': 'test',
                'currency': 'INR',
                'tax_percent': 18,
                'upi_enabled': true,
                'gateways': {
                  'RAZORPAY': {'enabled': true, 'mode': 'test', 'smart_collect_enabled': true},
                  'ZOHO_PAYMENTS': {'enabled': true, 'mode': 'sandbox', 'domain': 'IN'},
                },
              },
            },
          ],
          'versions': [],
          'summary': {'total_settings': 1},
        },
      };
    } else if (p.endsWith('/platform/config/payment_gateway/save-credentials')) {
      payload = {
        'success': true,
        'data': {'saved_keys': ['ZOHO_PAYMENTS_ACCOUNT_ID', 'ZOHO_PAYMENTS_DOMAIN']},
      };
    }
    return _GwFakeResponse(200, jsonEncode(payload));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _GwFakeHeaders implements HttpHeaders {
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

class _GwFakeResponse extends Stream<List<int>> implements HttpClientResponse {
  @override
  final int statusCode;
  final List<int> _bytes;
  final _GwFakeHeaders _headers = _GwFakeHeaders()
    ..set('content-type', 'application/json; charset=utf-8');

  _GwFakeResponse(this.statusCode, String body) : _bytes = utf8.encode(body);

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
    HttpOverrides.global = _GwHttpOverrides();
    SharedPreferences.setMockInitialValues({});
    MasterConfig.setBaseUrlForTest('http://localhost:9080');
  });

  setUp(() {
    AppConfig.configureForTesting(useLiveApi: false, webSameOrigin: 'http://localhost:9080');
    _GwHttpOverrides.calls.clear();
    SharedPreferences.setMockInitialValues({
      'platform_auth_token': 'test.jwt',
      'platform_user_json': jsonEncode({
        'id': 'u-owner-1',
        'email': 'owner@shamiit.com',
        'role': 'company_owner',
        'is_platform_owner': true,
        'permissions': ['*'],
      }),
    });
  });

  testWidgets(
      'PlatformConfigScreen Multi-Gateway Priority reordering & Zoho Vault Modal work cleanly across Desktop and Mobile',
      (tester) async {
      for (final vp in const [Size(1440, 900), Size(390, 844)]) {
        tester.view.physicalSize = vp;
        tester.view.devicePixelRatio = 1.0;

        final errors = <String>[];
        final orig = FlutterError.onError;
        FlutterError.onError = (details) {
          final msg = details.toString();
          if (msg.contains('overflowed') || msg.contains('RenderFlex')) {
            errors.add(msg);
          }
          orig?.call(details);
        };

        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              theme: ThemeData.light(),
              home: const Scaffold(
                body: PlatformConfigScreen(initialTab: 2),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump(const Duration(milliseconds: 300));

        expect(find.textContaining('Payment Gateway Orchestration'), findsOneWidget,
            reason: 'Http calls: ${_GwHttpOverrides.calls}');
        expect(find.text('PRIORITY #1 (PRIMARY)'), findsOneWidget);
        expect(find.text('Configure Zoho Vault Keys'), findsOneWidget);
        expect(errors, isEmpty, reason: 'Overflow detected on $vp: $errors');

        FlutterError.onError = orig;
      }

      // Test Priority Reordering + Zoho Vault Modal on Desktop
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: ThemeData.light(),
            home: const Scaffold(
              body: PlatformConfigScreen(initialTab: 2),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));

      final moveUpBtns = find.byIcon(Icons.arrow_upward_rounded);
      expect(moveUpBtns, findsNWidgets(2));
      await tester.ensureVisible(moveUpBtns.at(1));
      await tester.tap(moveUpBtns.at(1));
      await tester.pumpAndSettle();

      final zohoVaultBtn = find.text('Configure Zoho Vault Keys');
      await tester.ensureVisible(zohoVaultBtn);
      await tester.tap(zohoVaultBtn);
      await tester.pumpAndSettle();

      expect(find.text('Configure Zoho Payments Vault Credentials'), findsOneWidget);
      await tester.tap(find.text('Save to Platform Vault'));
      await tester.pumpAndSettle();

      expect(
        _GwHttpOverrides.calls.any((c) => c.contains('/platform/config/payment_gateway/save-credentials')),
        isTrue,
      );
  });
}
