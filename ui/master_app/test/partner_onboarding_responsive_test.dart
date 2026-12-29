import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shamiit_core/shamiit_core.dart';
import 'package:master_shamiit_com/screens/public/partner_onboarding/partner_onboarding.dart';
import 'package:master_shamiit_com/screens/public/widgets/shamiit_public_scaffold.dart';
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
      expect(find.text('Personal Income'), findsNothing);
      expect(find.text('Company / Business Income'), findsNothing);
      expect(find.textContaining('Investment Budget', findRichText: true), findsNothing);
      expect(find.textContaining('Selected Profile: Individual Partner'), findsOneWidget);
      expect(find.textContaining('Annual Salary / Income', findRichText: true), findsOneWidget);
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
          key: ValueKey('tracker_populated'),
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
      // Track Application support contact defaults match Website CMS footer, never legacy dummy values
      expect(find.text('+91 98765 43210'), findsNothing);
      expect(find.text('partners@edushamiit.com'), findsNothing);
      expect(find.text('+91 95484 50539'), findsAtLeastNWidgets(2));
      expect(find.text('info@shamiit.com'), findsAtLeastNWidgets(2));

      await pumpAndVerifyNoOverflow(
        tester,
        vp,
        const PartnerApplicationTrackerScreen(
          key: ValueKey('tracker_incomplete_draft'),
          initialRef: 'ESH-2026-939E45',
          initialTracking: {
            'application': {
              'id': '00000000-0000-0000-0000-000000939e45',
              'application_code': 'ESH-2026-939E45',
              'registration_type': 'individual',
              'status': 'EMAIL_VERIFICATION_PENDING',
              'current_step': 1,
              'email_verified': false,
              'phone_verified': false,
              'funding_type': 'self_funded',
              'created_at': '2026-12-27T04:12:00Z',
              'updated_at': '2026-12-27T04:17:00Z',
            },
            'progress': {
              'is_incomplete': true,
              'email_verified': false,
              'phone_verified': false,
              'has_kyc': true,
              'step1_done': false,
              'step2_done': false,
              'step3_done': false,
              'step4_done': false,
              'first_incomplete_step': 1,
              'resume_route': '/partner/onboarding/personal-details',
              'missing_items': [
                'Verify Email address via OTP',
                'Complete Financial & Funding profile (Step 2)',
              ],
            },
            'recent_updates': [
              {
                'new_status': 'EMAIL_VERIFICATION_PENDING',
                'reason': 'Personal/Business and tokenized KYC details saved.',
                'created_at': '2026-12-27T04:17:00Z',
              },
              {
                'new_status': 'DRAFT',
                'reason': 'Partner onboarding draft initialized.',
                'created_at': '2026-12-27T04:12:00Z',
              },
            ],
            'estimated_sla': '2 - 5 business days',
          },
        ),
      );
      expect(find.textContaining('Registration Incomplete'), findsAtLeastNWidgets(2));
      expect(find.textContaining('Resume Registration (Step 1)'), findsOneWidget);
      expect(find.text('Email OTP Verification Pending'), findsOneWidget);
      expect(find.text('Onboarding Draft Initialized'), findsOneWidget);
      expect(find.text('Under Review'), findsNothing);
      expect(find.text('Application Submitted'), findsNothing);
      expect(find.text('Application Review in Progress'), findsNothing);
      expect(find.text('Onboarding Completed'), findsNothing);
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

  testWidgets('Resume Draft dialog pop + GoRouter navigation has zero controller-dispose or _dependents assertions',
      (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final errors = <String>[];
    final orig = FlutterError.onError;
    FlutterError.onError = (details) {
      errors.add(details.toString());
    };
    addTearDown(() => FlutterError.onError = orig);

    final router = GoRouter(
      initialLocation: '/partner/application/track',
      routes: [
        GoRoute(
          path: '/partner/application/track',
          builder: (_, __) => const PartnerApplicationTrackerScreen(
            initialRef: 'ESH-2026-939E45',
            initialTracking: {
              'application': {
                'id': '00000000-0000-0000-0000-000000939e45',
                'application_code': 'ESH-2026-939E45',
                'registration_type': 'individual',
                'status': 'PHONE_VERIFICATION_PENDING',
                'current_step': 1,
                'email': 'te***@shamiit.com',
                'email_verified': true,
                'phone_verified': false,
                'funding_type': 'self_funded',
                'created_at': '2026-12-27T04:12:00Z',
                'updated_at': '2026-12-27T04:17:00Z',
              },
              'progress': {
                'is_incomplete': true,
                'email_verified': true,
                'phone_verified': false,
                'has_kyc': true,
                'step1_done': false,
                'first_incomplete_step': 1,
                'resume_route': '/partner/onboarding/personal-details',
                'missing_items': ['Verify Mobile number via OTP'],
              },
            },
          ),
        ),
        GoRoute(
          path: '/partner/onboarding/personal-details',
          builder: (_, __) => const PartnerPersonalDetailsScreen(),
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp.router(
          routerConfig: router,
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));

    // Open Tracker Resume OTP dialog, then close it and navigate via GoRouter to Step 1
    await tester.tap(find.textContaining('Resume Registration (Step 1)'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text('Verify Email to Resume Draft'), findsOneWidget);

    await tester.tap(find.text('Cancel'));
    await tester.pump();
    router.go('/partner/onboarding/personal-details');
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Personal / Business Details'), findsOneWidget);
    // Open Step 1 Resume Draft dialog and cancel cleanly as well
    await tester.tap(find.text('Resume Draft'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text('Resume Saved Onboarding Draft'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    expect(errors, isEmpty, reason: 'Unexpected FlutterErrors: $errors');
  });

  testWidgets('Partner searchable dropdowns render & filter DB lookup options from PartnerOnboardingSession',
      (tester) async {
    final prevLookups = PartnerOnboardingSession.instance.lookups;
    PartnerOnboardingSession.instance.lookups = {
      'GENDER': const [
        SystemLookupOption(code: 'MALE', label: 'Male'),
        SystemLookupOption(code: 'FEMALE', label: 'Female'),
      ],
      'INDIA_STATE': const [
        SystemLookupOption(code: 'UP', label: 'Uttar Pradesh'),
        SystemLookupOption(code: 'KA', label: 'Karnataka'),
      ],
      'PARTNER_SALARY_RANGE': const [
        SystemLookupOption(code: '5_10L', label: '₹5L – ₹10L / Year'),
      ],
      'PARTNER_BUSINESS_CATEGORY': const [
        SystemLookupOption(code: 'EDTECH', label: 'EdTech / IT Reseller'),
        SystemLookupOption(code: 'Others', label: 'Others'),
      ],
      'PARTNER_EXPERIENCE': const [
        SystemLookupOption(code: '0_2', label: '0 - 2 Years'),
      ],
      'PARTNER_COUNTRY': const [
        SystemLookupOption(code: 'IN', label: 'India'),
      ],
      'PARTNER_COVERAGE_RADIUS': const [
        SystemLookupOption(code: '25', label: '25 km radius'),
      ],
    };
    addTearDown(() => PartnerOnboardingSession.instance.lookups = prevLookups);

    expect(sanitizeMojibakeLabel('Below â‚¹5,00,000 / Year'), 'Below ₹5,00,000 / Year');

    await pumpAndVerifyNoOverflow(tester, const Size(1440, 900), const PartnerPersonalDetailsScreen());
    expect(find.byType(AppSearchableDropdownFormField<String>), findsAtLeastNWidgets(2));

    // Open searchable State dropdown and filter for Karnataka
    final stateHint = find.text('Select state');
    await tester.ensureVisible(stateHint);
    await tester.tap(stateHint);
    await tester.pumpAndSettle();

    expect(find.text('Uttar Pradesh'), findsAtLeastNWidgets(1));
    expect(find.text('Karnataka'), findsAtLeastNWidgets(1));

    final searchField = find.byType(TextField).last;
    await tester.enterText(searchField, 'Karna');
    await tester.pumpAndSettle();

    expect(find.text('Karnataka'), findsAtLeastNWidgets(1));
    await tester.tap(find.text('Karnataka').last);
    await tester.pumpAndSettle();
    expect(find.text('Karnataka'), findsAtLeastNWidgets(1));

    // Verify Step 2 renders optional earning + sector with Others custom input and no Investment Budget
    await pumpAndVerifyNoOverflow(tester, const Size(1440, 900), const PartnerFinancialDetailsScreen());
    expect(find.byType(AppSearchableDropdownFormField<String>), findsAtLeastNWidgets(3));
    expect(find.textContaining('Specify Sector / Category', findRichText: true), findsNothing);
    final sectorField = find.text('EdTech / IT Reseller');
    await tester.ensureVisible(sectorField);
    await tester.tap(sectorField);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Others').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('Specify Sector / Category', findRichText: true), findsOneWidget);

    // Verify Step 2 adapts cleanly to Business Entity selected in Step 1
    final prevApp = PartnerOnboardingSession.instance.application;
    PartnerOnboardingSession.instance.application = {'registration_type': 'business'};
    addTearDown(() => PartnerOnboardingSession.instance.application = prevApp);
    await pumpAndVerifyNoOverflow(tester, const Size(1440, 900), const PartnerFinancialDetailsScreen(key: ValueKey('biz_step2')));
    expect(find.textContaining('Selected Profile: Business Entity'), findsOneWidget);
    expect(find.textContaining('Annual Turnover (Last Financial Year)', findRichText: true), findsOneWidget);
    expect(find.textContaining('Annual Salary / Income', findRichText: true), findsNothing);

    await pumpAndVerifyNoOverflow(tester, const Size(1440, 900), const PartnerZoneSelectionScreen());
    expect(find.byType(AppSearchableDropdownFormField<String>), findsOneWidget);
    expect(find.byType(AppSearchableDropdownFormField<int>), findsOneWidget);
  });

  testWidgets('EduSHAMIIT Feature Showcase & all 7 module dashboards render with zero overflow across Desktop, Tablet & Mobile',
      (tester) async {
    for (final vp in const [Size(1440, 900), Size(900, 760), Size(390, 844)]) {
      await pumpAndVerifyNoOverflow(
        tester,
        vp,
        const PartnerFeaturesScreen(moduleSlug: 'all'),
      );
      expect(
        find.textContaining('Comprehensive Features for', findRichText: true),
        findsOneWidget,
      );
      expect(
        find.textContaining('Explore EduSHAMIIT ERP', findRichText: true),
        findsOneWidget,
      );
      expect(find.text('AI-Powered Education Management'), findsOneWidget);
      expect(find.text('Academic Management'), findsAtLeastNWidgets(1));

      for (final mod in EduFeatureCatalog.modules) {
        await pumpAndVerifyNoOverflow(
          tester,
          vp,
          PartnerFeaturesScreen(moduleSlug: mod.slug),
        );
        expect(find.text(mod.overviewQuestion), findsOneWidget);
        expect(find.text('Key Features'), findsOneWidget);
        expect(find.text('Benefits for Your Institution'), findsOneWidget);
        expect(find.text(mod.bottomStripLabel), findsOneWidget);
      }
    }
  });

  testWidgets('EduSHAMIIT Features navigation & interactive Demo / Watch Overview / Directory modals work cleanly',
      (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final router = GoRouter(
      initialLocation: '/edushamiit-features',
      routes: [
        GoRoute(
          path: '/edushamiit-features',
          builder: (_, __) => const PartnerFeaturesScreen(moduleSlug: 'all'),
        ),
        GoRoute(
          path: '/edushamiit-features/:slug',
          builder: (_, state) => PartnerFeaturesScreen(
            moduleSlug: state.pathParameters['slug'] ?? 'all',
          ),
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();

    // Open Watch Overview modal
    await tester.tap(find.text('Watch Overview (2 min)'));
    await tester.pumpAndSettle();
    expect(find.textContaining('2-Minute Interactive Tour'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.close_rounded));
    await tester.pumpAndSettle();

    // Open See All Features 25+ modules modal
    await tester.ensureVisible(find.text('See All Features'));
    await tester.tap(find.text('See All Features'));
    await tester.pumpAndSettle();
    expect(find.textContaining('25+ Modules'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();

    // Open Request a Demo modal
    await tester.ensureVisible(find.text('Request a Demo').first);
    await tester.tap(find.text('Request a Demo').first);
    await tester.pumpAndSettle();
    expect(find.text('Request a Live Demo'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.close_rounded));
    await tester.pumpAndSettle();

    // Navigate to System & Integration via sidebar item
    await tester.ensureVisible(find.text('System & Integration').first);
    await tester.tap(find.text('System & Integration').first);
    await tester.pumpAndSettle();
    expect(find.text('What is System & Integration?'), findsOneWidget);
    expect(find.text('Popular Integrations'), findsOneWidget);

    // Top bar shows canonical SHAMIIT company brand, Features (/edushamiit-features), Start Onboarding & Login, and common home footer renders
    expect(find.byType(PartnerPortalHeaderBar), findsOneWidget);
    final headerFinder = find.byType(PartnerPortalHeaderBar);
    expect(find.descendant(of: headerFinder, matching: find.text('SHAMIIT')), findsOneWidget);
    expect(
      find.descendant(
        of: headerFinder,
        matching: find.text('Shami Innovation and Technologies LLP'),
      ),
      findsOneWidget,
    );
    expect(find.descendant(of: headerFinder, matching: find.text('Plans')), findsNothing);
    expect(find.descendant(of: headerFinder, matching: find.text('Partner Program')), findsNothing);
    expect(find.descendant(of: headerFinder, matching: find.text('Features')), findsOneWidget);
    expect(find.descendant(of: headerFinder, matching: find.text('Start Onboarding')), findsOneWidget);
    expect(find.descendant(of: headerFinder, matching: find.text('Login')), findsOneWidget);
    expect(find.byType(ShamiitPublicFooter), findsOneWidget);
    expect(find.text('Quick Links'), findsOneWidget);
    expect(find.text('Platforms & Store'), findsOneWidget);
  });

  testWidgets('Step 1 international country toggle & Step 4 locked-provider Card / NetBanking / Dynamic QR panels work cleanly',
      (tester) async {
    final prevLookups = PartnerOnboardingSession.instance.lookups;
    final prevApp = Map<String, dynamic>.from(PartnerOnboardingSession.instance.application);
    PartnerOnboardingSession.instance.lookups = {
      'GENDER': const [SystemLookupOption(code: 'Male', label: 'Male')],
      'INDIA_STATE': const [SystemLookupOption(code: 'Delhi', label: 'Delhi')],
      'PARTNER_COUNTRY': const [
        SystemLookupOption(code: 'India', label: 'India', description: '+91 | IN'),
        SystemLookupOption(code: 'United States', label: 'United States', description: '+1 | US'),
      ],
      'INTERNATIONAL_ID_TYPE': const [
        SystemLookupOption(code: 'Passport', label: 'Passport Number'),
        SystemLookupOption(code: 'National ID', label: 'National ID'),
      ],
      'NETBANKING_BANK': const [
        SystemLookupOption(code: 'HDFC', label: 'HDFC Bank'),
        SystemLookupOption(code: 'ICIC', label: 'ICICI Bank'),
      ],
    };
    PartnerOnboardingSession.instance.application = {
      'registration_type': 'individual',
      'funding_type': 'self_funded',
      'plan_code': 'edushamiit_premium',
      'base_amount': 199000,
      'tax_amount': 35820,
      'total_payable': 234820,
    };
    addTearDown(() {
      PartnerOnboardingSession.instance.lookups = prevLookups;
      PartnerOnboardingSession.instance.application = prevApp;
    });

    // 1. Step 1 Country selection dynamically switches fields for International applicants
    await pumpAndVerifyNoOverflow(
      tester,
      const Size(1440, 960),
      const PartnerPersonalDetailsScreen(),
    );
    expect(find.textContaining('Aadhaar Card Number', findRichText: true), findsOneWidget);
    expect(find.textContaining('Country', findRichText: true), findsAtLeastNWidgets(1));

    await tester.ensureVisible(find.text('India').first);
    await tester.tap(find.text('India').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('United States').last);
    await tester.pumpAndSettle();

    expect(find.textContaining('Government ID Type', findRichText: true), findsOneWidget);
    expect(find.textContaining('Passport Number', findRichText: true), findsOneWidget);
    expect(find.textContaining('Postal / ZIP Code', findRichText: true), findsOneWidget);
    expect(find.textContaining('State / Province / Region', findRichText: true), findsOneWidget);

    // 2. Step 4 never renders gateway override ChoiceChips and supports Card, NetBanking & Exact QR
    await pumpAndVerifyNoOverflow(
      tester,
      const Size(1440, 960),
      const PartnerPaymentActivationScreen(),
    );
    expect(find.textContaining('Auto ('), findsNothing);
    expect(find.text('Exact: ₹2,34,820'), findsOneWidget);

    await tester.ensureVisible(find.text('Credit / Debit Card'));
    await tester.tap(find.text('Credit / Debit Card'));
    await tester.pumpAndSettle();
    expect(find.text('Credit / Debit Card Checkout'), findsOneWidget);
    expect(find.textContaining('Name on Card', findRichText: true), findsOneWidget);
    expect(find.text('Visa / Mastercard'), findsOneWidget);

    await tester.ensureVisible(find.text('Net Banking'));
    await tester.tap(find.text('Net Banking'));
    await tester.pumpAndSettle();
    expect(find.text('Select Your Net Banking Bank'), findsOneWidget);
    expect(find.text('HDFC Bank'), findsAtLeastNWidgets(1));
  });
}
