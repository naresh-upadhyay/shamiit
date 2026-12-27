import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shamiit_core/widgets/master_ui_kit.dart';
import 'package:master_shamiit_com/screens/public/partner_onboarding/partner_onboarding.dart';
import 'package:master_shamiit_com/platform/screens/platform_partner_management_screen.dart';
import 'package:master_shamiit_com/platform/global_search_palette.dart';

void main() {
  setUp(() {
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

  Future<void> pumpAndVerifyNoOverflow(
    WidgetTester tester,
    Size viewport,
    Widget child,
  ) async {
    tester.view.physicalSize = viewport;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final errors = <String>[];
    final orig = FlutterError.onError;
    FlutterError.onError = (details) {
      final msg = details.toString();
      if (msg.contains('overflowed') || msg.contains('RenderFlex')) {
        errors.add(msg);
      }
      orig?.call(details);
    };
    addTearDown(() => FlutterError.onError = orig);

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: buildMasterTheme(brightness: Brightness.light),
          home: child,
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 250));
    expect(errors, isEmpty, reason: 'Unexpected layout overflow on $viewport: $errors');
  }

  testWidgets('Partner Step 1 Personal/Business toggle & responsive layout on Desktop and Mobile',
      (tester) async {
    for (final vp in const [Size(1440, 900), Size(390, 844)]) {
      await pumpAndVerifyNoOverflow(tester, vp, const PartnerPersonalDetailsScreen());
      expect(find.textContaining('Personal (Individual Partner)'), findsOneWidget);
      expect(find.textContaining('Business (Company / Organization)'), findsOneWidget);
      await tester.ensureVisible(find.text('Business (Company / Organization)'));
      await tester.tap(find.text('Business (Company / Organization)'));
      await tester.pump(const Duration(milliseconds: 120));
      expect(find.text('Enter registered company name'), findsOneWidget);
    }
  });

  testWidgets('Partner Financial, Zone, Payment, Success, Loan Submitted & Tracker screens render with zero overflow',
      (tester) async {
    for (final vp in const [Size(1440, 900), Size(390, 844)]) {
      await pumpAndVerifyNoOverflow(tester, vp, const PartnerFinancialDetailsScreen());
      expect(find.text('Self Funded'), findsAtLeastNWidgets(1));
      expect(find.text('Loan'), findsAtLeastNWidgets(1));

      await pumpAndVerifyNoOverflow(tester, vp, const PartnerZoneSelectionScreen());
      expect(find.textContaining('Do you want a Dedicated Zone?'), findsOneWidget);

      await pumpAndVerifyNoOverflow(tester, vp, const PartnerPaymentActivationScreen());
      await pumpAndVerifyNoOverflow(tester, vp, const PartnerPaymentSuccessScreen());
      expect(find.textContaining('Awaiting Gateway Verification'), findsOneWidget);

      await pumpAndVerifyNoOverflow(tester, vp, const PartnerLoanSubmittedScreen(loanRef: 'LOAN-ESH-2026-TEST'));
      expect(find.textContaining('LOAN-ESH-2026-TEST'), findsOneWidget);

      await pumpAndVerifyNoOverflow(tester, vp, const PartnerApplicationTrackerScreen());
      expect(find.textContaining('Track Application Status'), findsAtLeastNWidgets(1));

      await pumpAndVerifyNoOverflow(
        tester,
        vp,
        const PartnerApplicationTrackerScreen(
          initialRef: 'LOAN-ESH-2026-0148',
          initialTracking: {
            'application': {
              'application_code': 'ESH-PART-2026-0148',
              'registration_type': 'individual',
              'status': 'UNDER_REVIEW',
              'funding_type': 'loan',
              'earning_type': 'Salary',
              'annual_income_range': '₹12,00,000 / Year',
              'zone_summary': 'Uttar Pradesh (226010)\nRadius: 50 km',
              'plan_code': 'edushamiit_premium',
              'submitted_at': '2026-12-19T12:54:00Z',
              'updated_at': '2026-12-20T05:40:00Z',
              'missing_info_requests': ['Signed board resolution'],
            },
            'loan': {'loan_reference': 'LOAN-ESH-2026-0148', 'status': 'UNDER_REVIEW'},
            'recent_updates': [
              {
                'new_status': 'UNDER_REVIEW',
                'reason': 'Your application is now under review by our finance team.',
                'created_at': '2026-12-20T05:40:00Z',
              },
              {
                'new_status': 'LOAN_SUBMITTED',
                'reason': 'Your loan application has been successfully submitted.',
                'created_at': '2026-12-19T12:54:00Z',
              },
            ],
            'estimated_sla': '2 - 5 business days',
          },
        ),
      );
      expect(find.text('Application Details'), findsOneWidget);
      expect(find.text('Recent Updates'), findsOneWidget);
      expect(find.text('Estimated Time'), findsOneWidget);
      expect(find.text('Application Review in Progress'), findsOneWidget);
      expect(find.text('Need Help?'), findsOneWidget);
    }
  });

  testWidgets('Admin Partner Management Hub & Global Search entries exist cleanly',
      (tester) async {
    await pumpAndVerifyNoOverflow(
      tester,
      const Size(1440, 900),
      const Scaffold(body: PlatformPartnerManagementScreen()),
    );
    expect(find.text('EduSHAMIIT Partner Management Hub'), findsOneWidget);

    final catalog = buildGlobalSearchCatalog();
    expect(catalog.any((e) => e.route == '/platform/partners/hub'), isTrue);
    expect(catalog.any((e) => e.route == '/platform/partners/hub?tab=3'), isTrue);
  });
}
