import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shamiit_core/shamiit_core.dart';
import 'package:master_shamiit_com/platform/screens/platform_partner_management_screen.dart';

class _HubHttpOverrides extends HttpOverrides {
  static bool failHubOverview = false;
  static final List<String> requestedPaths = [];

  @override
  HttpClient createHttpClient(SecurityContext? context) => _HubHttpClient();
}

class _HubHttpClient implements HttpClient {
  @override
  bool autoUncompress = true;

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async =>
      _HubHttpRequest(method, url);

  @override
  Future<HttpClientRequest> getUrl(Uri url) => openUrl('GET', url);

  @override
  Future<HttpClientRequest> postUrl(Uri url) => openUrl('POST', url);

  @override
  Future<HttpClientRequest> putUrl(Uri url) => openUrl('PUT', url);

  @override
  void close({bool force = false}) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _HubHttpRequest implements HttpClientRequest {
  _HubHttpRequest(this.method, this.uri);
  @override
  final String method;
  @override
  final Uri uri;
  final _headers = _HubHttpHeaders();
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
    _HubHttpOverrides.requestedPaths.add('$method $p');

    final dashboard = {
      'kpis': {
        'total_partners': 5,
        'active_partners': 3,
        'suspended_partners': 1,
        'pending_applications': 2,
        'under_kyc_verification': 1,
        'pending_loan_applications': 1,
        'approved_loans': 1,
        'rejected_applications': 0,
        'pending_payments': 1,
        'total_partner_revenue': 116820.0,
        'zones_assigned': 2,
        'total_zones': 10,
        'provisioning_failures': 0,
      },
      'plan_distribution': [
        {'plan_code': 'growth_partner', 'count': 3, 'pipeline_value': 177000.0},
      ],
      'geographic_distribution': [
        {'region': 'Uttar Pradesh', 'count': 4},
      ],
      'trends': [
        {'day': '27 Dec', 'applications': 2, 'activations': 1, 'revenue': 59000.0},
        {'day': '28 Dec', 'applications': 3, 'activations': 2, 'revenue': 57820.0},
      ],
    };

    final appsData = {
      'items': [
        {
          'id': 'app-1',
          'application_code': 'ESH-2026-1001',
          'applicant_name': 'Aarav Tech Solutions',
          'registration_type': 'company',
          'funding_type': 'self_funded',
          'plan_code': 'growth_partner',
          'zone_summary': 'Noida Sector 62',
          'email': 'aarav@example.com',
          'email_verified': true,
          'phone_verified': true,
          'kyc_status': 'verified',
          'status': 'PARTNER_ACTIVATION_PENDING',
          'total_payable': 116820.0,
        },
      ],
      'total': 1,
      'page': 1,
      'page_size': 50,
    };

    final kycData = [
      {
        'id': 'kyc-1',
        'application_id': 'app-1',
        'application_code': 'ESH-2026-1001',
        'applicant_name': 'Aarav Tech Solutions',
        'registration_type': 'company',
        'pan_masked': 'ABCDE****F',
        'aadhaar_last4': '9012',
        'gstin': '09ABCDE1234F1Z5',
        'verification_status': 'pending',
        'public_notes': 'Awaiting final check',
      },
    ];

    final loansData = [
      {
        'id': 'loan-1',
        'application_id': 'app-1',
        'application_code': 'ESH-2026-1001',
        'loan_reference': 'LOAN-2026-77',
        'applicant_name': 'Aarav Tech Solutions',
        'plan_code': 'growth_partner',
        'zone_summary': 'Noida Sector 62',
        'requested_financing_amount': 90000.0,
        'annual_income_or_turnover': '25L-1Cr',
        'investment_budget': '1L-3L',
        'status': 'SUBMITTED',
      },
    ];

    final zonesData = [
      {
        'id': 'zone-1',
        'zone_code': 'UP-GBN-01',
        'zone_name': 'Greater Noida West',
        'zone_type': 'domestic',
        'country': 'India',
        'state': 'Uttar Pradesh',
        'district': 'Gautam Buddha Nagar',
        'city': 'Greater Noida',
        'pincode': '201306',
        'coverage_radius_km': 50,
        'availability_status': 'available',
        'zone_surcharge': 5000.0,
        'is_exclusive': true,
        'is_active': true,
      },
    ];

    final plansData = {
      'plans': [
        {
          'id': 'plan-1',
          'code': 'growth_partner',
          'name': 'Growth Partner',
          'billing_cycle': 'yearly',
          'actual_yearly_fee_inr': 59990.0,
          'current_yearly_fee_inr': 49990.0,
          'annual_fee': 49990.0,
          'discount_pct_inr': 16.67,
          'actual_yearly_fee_usd': 799.0,
          'current_yearly_fee_usd': 649.0,
          'discount_pct_usd': 18.77,
          'tax_rate_pct': 18.0,
          'default_revenue_share_pct': 15.0,
          'max_institutes': 25,
          'max_students': 10000,
          'version_number': 2,
          'is_active': true,
        },
      ],
      'versions': [
        {
          'id': 'ver-1',
          'plan_code': 'growth_partner',
          'version_number': 2,
          'change_summary': 'Updated limits',
          'created_at': '2026-12-28T10:00:00Z',
        },
      ],
    };

    final paymentsData = [
      {
        'id': 'pay-1',
        'transaction_ref': 'TXN-2026-991',
        'application_code': 'ESH-2026-1001',
        'applicant_name': 'Aarav Tech Solutions',
        'payment_method': 'upi',
        'gateway_name': 'razorpay',
        'gateway_payment_id': 'pay_Rzp123',
        'base_amount': 99000.0,
        'tax_amount': 17820.0,
        'total_amount': 116820.0,
        'refund_amount': 0.0,
        'status': 'pending_verification',
      },
    ];

    final outboxData = [
      {
        'id': 'out-1',
        'task_type': 'central_identity_sync',
        'partner_id': 'p-1',
        'status': 'completed',
        'attempts': 1,
        'updated_at': '2026-12-28T12:00:00Z',
      },
    ];

    // Matches PostgreSQL fn_partner_admin_get_settings() returning a List!
    final settingsList = [
      {
        'config_key': 'activation_prerequisites',
        'config_value': {
          'upi_vpa': 'shamiit@upi',
          'gst_rate_pct': 18,
          'loan_review_sla_days': 3,
          'support_phone': '+91 95484 50539',
          'support_email': 'partners@shamiit.com',
        },
        'description': 'Partner activation & checkout prerequisites',
      },
      {
        'config_key': '0970623f-d4da-487e-ba3d-7cc8e2a389d1',
        'config_value': <String, dynamic>{},
        'description': 'Stale test row',
      },
    ];

    final auditData = [
      {
        'id': 'aud-1',
        'application_code': 'ESH-2026-1001',
        'previous_status': 'KYC_PENDING',
        'new_status': 'PARTNER_ACTIVATION_PENDING',
        'actor_email': 'owner@shamiit.com',
        'actor_role': 'admin_reviewer',
        'reason': 'Approved KYC & application',
        'created_at': '2026-12-28T11:30:00Z',
      },
    ];

    int code = 200;
    dynamic body = {'success': true, 'data': {}};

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
    } else if (p.endsWith('/v1/admin/partners/hub-overview')) {
      if (_HubHttpOverrides.failHubOverview) {
        code = 404;
        body = {'success': false, 'detail': 'Not found'};
      } else {
        body = {
          'success': true,
          'data': {
            'dashboard': dashboard,
            'applications': appsData,
            'kyc': kycData,
            'loans': loansData,
            'zones': zonesData,
            'plans': plansData,
            'payments': paymentsData,
            'outbox': outboxData,
            'settings': settingsList,
            'audit_logs': auditData,
          },
        };
      }
    } else if (p.endsWith('/v1/admin/partners/dashboard')) {
      body = {'success': true, 'data': dashboard};
    } else if (p.endsWith('/v1/admin/partners/applications')) {
      body = {'success': true, 'data': appsData};
    } else if (p.endsWith('/v1/admin/partners/kyc')) {
      body = {'success': true, 'data': kycData};
    } else if (p.endsWith('/v1/admin/partners/loans')) {
      body = {'success': true, 'data': loansData};
    } else if (p.endsWith('/v1/admin/partners/zones')) {
      body = {'success': true, 'data': zonesData};
    } else if (p.endsWith('/v1/admin/partners/plans')) {
      body = {'success': true, 'data': plansData};
    } else if (p.endsWith('/v1/admin/partners/payments')) {
      body = {'success': true, 'data': paymentsData};
    } else if (p.endsWith('/v1/admin/partners/provisioning-outbox')) {
      body = {'success': true, 'data': outboxData};
    } else if (p.endsWith('/v1/admin/partners/settings')) {
      body = {'success': true, 'data': settingsList};
    } else if (p.endsWith('/v1/admin/partners/audit-logs')) {
      body = {'success': true, 'data': auditData};
    } else if (p.contains('/v1/admin/partners/settings/')) {
      body = {'success': true, 'data': {'config_key': 'activation_prerequisites'}};
    } else if (p.endsWith('/v1/admin/partners/reports/export')) {
      return _HubHttpResponse(200, 'ApplicationID,Type\nESH-2026-1001,company\n');
    }

    return _HubHttpResponse(code, jsonEncode(body));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _HubHttpHeaders implements HttpHeaders {
  _HubHttpHeaders([Map<String, List<String>>? initial]) {
    if (initial != null) {
      _map.addAll(initial);
    }
  }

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
  List<String>? operator [](String name) => _map[name.toLowerCase()];

  @override
  String? value(String name) => _map[name.toLowerCase()]?.firstOrNull;

  @override
  void forEach(void Function(String name, List<String> values) action) {
    _map.forEach(action);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _HubHttpResponse extends Stream<List<int>> implements HttpClientResponse {
  _HubHttpResponse(this.statusCode, this._body);
  @override
  final int statusCode;
  final String _body;

  @override
  int get contentLength => utf8.encode(_body).length;

  @override
  bool get isRedirect => false;

  @override
  bool get persistentConnection => false;

  @override
  String get reasonPhrase => statusCode >= 400 ? 'Error' : 'OK';

  @override
  List<RedirectInfo> get redirects => const [];

  @override
  HttpClientResponseCompressionState get compressionState =>
      HttpClientResponseCompressionState.notCompressed;

  @override
  HttpHeaders get headers => _HubHttpHeaders({
        'content-type': ['application/json; charset=utf-8'],
      });

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int> event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) {
    return Stream<List<int>>.fromIterable([utf8.encode(_body)]).listen(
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
    HttpOverrides.global = _HubHttpOverrides();
  });

  setUp(() {
    ApiService().clearCache();
    _HubHttpOverrides.failHubOverview = false;
    _HubHttpOverrides.requestedPaths.clear();
    HttpOverrides.global = _HubHttpOverrides();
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

  testWidgets(
      'All 10 Partner Management Hub tabs load data cleanly via hub-overview and fallback',
      (tester) async {
    await HttpOverrides.runWithHttpOverrides(() async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      for (final useFallback in [false, true]) {
      ApiService().clearCache();
      _HubHttpOverrides.failHubOverview = useFallback;
      _HubHttpOverrides.requestedPaths.clear();

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: buildMasterTheme(brightness: Brightness.light),
            home: Scaffold(
              body: PlatformPartnerManagementScreen(
                key: ValueKey('hub_$useFallback'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      Future<void> tapHubTab(String label) async {
        final tabFinder = find.descendant(
          of: find.byType(PlatformTabBar),
          matching: find.textContaining(label),
        );
        await tester.ensureVisible(tabFinder);
        await tester.tap(tabFinder);
        await tester.pumpAndSettle();
      }

      // Tab 0: Dashboard
      expect(find.text('14-Day Applications & Activations Trend'), findsOneWidget);
      expect(find.text('Uttar Pradesh'), findsOneWidget);

      // Tab 1: Applications
      await tapHubTab('Applications');
      expect(find.textContaining('ESH-2026-1001'), findsOneWidget);
      expect(find.text('New Application'), findsOneWidget);
      expect(find.text('Delete'), findsAtLeastNWidgets(1));

      // Tab 2: KYC Verification
      await tapHubTab('KYC Verification');
      expect(find.textContaining('ABCDE****F'), findsOneWidget);
      expect(find.text('Add KYC Record'), findsOneWidget);

      // Tab 3: Loan Reviews
      await tapHubTab('Loan Reviews');
      expect(find.textContaining('LOAN-2026-77'), findsOneWidget);
      expect(find.text('Add Loan Entry'), findsOneWidget);

      // Tab 4: Zone Management
      await tapHubTab('Zone Management');
      expect(find.textContaining('UP-GBN-01'), findsOneWidget);
      expect(find.text('Delete'), findsAtLeastNWidgets(1));

      // Consolidated into Partner Plans & Billing: Plan Management & Payments & Ledger are no longer tabs in the Hub
      expect(find.descendant(of: find.byType(PlatformTabBar), matching: find.text('Plan Management')), findsNothing);
      expect(find.descendant(of: find.byType(PlatformTabBar), matching: find.text('Payments & Ledger')), findsNothing);

      // Tab 5: Activation & Provisioning Outbox
      await tapHubTab('Activation');
      expect(find.text('Provisioning Outbox Queue'), findsOneWidget);
      expect(find.textContaining('central_identity_sync'), findsOneWidget);
      expect(find.text('Queue Task'), findsOneWidget);

      // Tab 6: Settings (List response from fn_partner_admin_get_settings!)
      await tapHubTab('Settings');
      expect(find.text('Save Onboarding Config'), findsOneWidget);
      expect(find.text('shamiit@upi'), findsAtLeastNWidgets(1));
      // Empty UUID junk keys must be filtered out from settings table
      expect(find.textContaining('0970623f-d4da-487e-ba3d-7cc8e2a389d1'), findsNothing);

      // Update email and save — must stay on Settings tab instead of snapping back
      final emailField = find.widgetWithText(TextField, 'Partner Desk Support Email');
      await tester.enterText(emailField, 'desk-updated@edushamiit.com');
      await tester.tap(find.text('Save Onboarding Config'));
      await tester.pumpAndSettle();
      expect(
        _HubHttpOverrides.requestedPaths
            .any((p) => p.contains('PUT /api/v1/admin/partners/settings/activation_prerequisites')),
        isTrue,
      );
      expect(find.text('Save Onboarding Config'), findsOneWidget);

      // Tab 9: Audit & Reports
      await tapHubTab('Audit & Reports');
      expect(find.textContaining('Approved KYC & application'), findsOneWidget);
      expect(find.text('Download Applications CSV'), findsOneWidget);
    }
    }, _HubHttpOverrides());
  });

  testWidgets(
      'Partner Management Hub renders cleanly on mobile viewport without overflow',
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
              body: PlatformPartnerManagementScreen(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('EduSHAMIIT Partner Management Hub'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }, _HubHttpOverrides());
  });
}
