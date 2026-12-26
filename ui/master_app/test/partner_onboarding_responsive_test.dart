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
