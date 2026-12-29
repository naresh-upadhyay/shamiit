import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shamiit_core/shamiit_core.dart';
import 'package:master_shamiit_com/screens/public/public_announcements_screen.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('Public Announcements & Portal Management Tests', () {
    testWidgets(
      'PublicAnnouncementsScreen renders cleanly across Desktop (1440x900) and Mobile (390x844) with zero overflow',
      (tester) async {
        final origOnError = FlutterError.onError;
        final errors = <String>[];
        FlutterError.onError = (d) {
          final s = d.toString();
          if (s.contains('overflowed') || s.contains('Exception')) {
            errors.add(s);
          }
        };
        try {
          for (final size in [const Size(1440, 900), const Size(390, 844)]) {
            tester.view.physicalSize = size;
            tester.view.devicePixelRatio = 1.0;

            await tester.pumpWidget(
              const ProviderScope(
                child: MaterialApp(
                  home: PublicAnnouncementsScreen(),
                ),
              ),
            );
            await tester.pump(const Duration(milliseconds: 200));
            await tester.pump(const Duration(milliseconds: 200));

            expect(find.textContaining('Latest Announcements'), findsOneWidget);
            expect(
                find.textContaining('Announcement Highlights'), findsOneWidget);
            expect(
                find.textContaining('Get Announcement Updates'), findsOneWidget);
            expect(find.textContaining('Announcement Archives'), findsOneWidget);
            expect(find.text('Subscribe'), findsOneWidget);
          }
        } finally {
          FlutterError.onError = origOnError;
          tester.view.resetPhysicalSize();
        }

        expect(errors, isEmpty, reason: 'Unexpected errors/overflow: $errors');
      },
    );

    testWidgets(
      'PublicAnnouncementsScreen validates subscriber email input cleanly',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        await tester.pumpWidget(
          const ProviderScope(
            child: MaterialApp(
              home: PublicAnnouncementsScreen(),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 250));

        final subBtn = find.text('Subscribe');
        await Scrollable.ensureVisible(
          tester.element(subBtn),
          alignment: 0.5,
        );
        await tester.pump();
        await tester.tap(subBtn);
        await tester.pump(const Duration(milliseconds: 100));

        expect(
            find.text('Please enter a valid email address.'), findsOneWidget);

        // Now enter valid email without consent checked -> shows consent reminder
        final emailField =
            find.widgetWithText(TextField, 'Enter your email address');
        await Scrollable.ensureVisible(
          tester.element(emailField),
          alignment: 0.5,
        );
        await tester.pump();
        await tester.enterText(emailField, 'visitor@example.org');
        await Scrollable.ensureVisible(
          tester.element(subBtn),
          alignment: 0.5,
        );
        await tester.pump();
        await tester.tap(subBtn);
        await tester.pump(const Duration(milliseconds: 100));
        expect(
            find.text('Please accept the email updates consent checkbox first.'),
            findsOneWidget);
      },
    );

    testWidgets(
      'PublicAnnouncementsScreen supports category route normalization (product-launches)',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        await tester.pumpWidget(
          const ProviderScope(
            child: MaterialApp(
              home: PublicAnnouncementsScreen(
                initialCategory: 'product-launches',
                initialDivision: 'edushamiit',
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 250));
        expect(find.textContaining('Category: Product & Launches'),
            findsOneWidget);
        expect(find.textContaining('Division: EduSHAMIIT ERP'), findsOneWidget);
      },
    );

    testWidgets(
      'PublicAnnouncementDetailScreen mounts cleanly without crashing',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        await tester.pumpWidget(
          const ProviderScope(
            child: MaterialApp(
              home: PublicAnnouncementDetailScreen(
                slug: 'edushamiit-release-note',
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 250));
        expect(find.byType(PublicAnnouncementDetailScreen), findsOneWidget);
      },
    );

    testWidgets(
      'Portal AnnouncementsScreen exposes 4 Portal tabs, Categories & Divisions, and Public Website form fields',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final prevPlatformMode = ApiService.isPlatformMode;
        final prevPlatformUser = ApiService.platformUser;
        ApiService.isPlatformMode = true;
        ApiService.platformUser = const {
          'id': 'u-owner-1',
          'full_name': 'Platform Owner',
          'email': 'owner@shamiit.com',
          'is_platform_owner': true,
          'permissions': ['*'],
        };
        addTearDown(() {
          ApiService.isPlatformMode = prevPlatformMode;
          ApiService.platformUser = prevPlatformUser;
        });

        final container = ProviderContainer();
        addTearDown(container.dispose);
        container
            .read(permissionProvider.notifier)
            .applyPlatformIdentity(ApiService.platformUser!);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(
              home: AnnouncementsScreen(),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 250));

        expect(find.text('Announcements Feed'), findsOneWidget);
        expect(find.text('Public Subscribers'), findsOneWidget);
        expect(find.text('Categories & Divisions'), findsOneWidget);
        expect(find.text('Customize Public Page'), findsOneWidget);

        // Open Create form and verify Public Website publish switch, divisions, markdown & featured toggle
        await tester.tap(find.text('Create Announcement'));
        await tester.pump(const Duration(milliseconds: 200));

        expect(find.text('Publish on Public Website (/announcements)'),
            findsOneWidget);
        expect(find.text('Markdown / Rich Text Body'), findsOneWidget);
        expect(find.text('Products & Business Divisions'), findsOneWidget);
        expect(
            find.text('Feature in "Featured Announcements" Hero Carousel'),
            findsOneWidget);
        expect(
            find.text(
                'Send Email Notification to Subscribed Users When Published'),
            findsOneWidget);

        // Switch to Public Subscribers tab
        await tester.tap(find.text('Public Subscribers'));
        await tester.pump(const Duration(milliseconds: 200));
        expect(find.byType(PublicSubscribersAdminTab), findsOneWidget);
        expect(find.text('Bulk Import'), findsOneWidget);
        expect(find.text('Export CSV'), findsOneWidget);

        // Switch to Categories & Divisions tab
        await tester.tap(find.text('Categories & Divisions'));
        await tester.pump(const Duration(milliseconds: 200));
        expect(find.byType(PublicAnnouncementTaxonomiesTab), findsOneWidget);

        // Switch to Customize Public Page tab
        await tester.tap(find.text('Customize Public Page'));
        await tester.pump(const Duration(milliseconds: 200));
        expect(find.byType(PublicAnnouncementsCmsTab), findsOneWidget);
      },
    );
  });
}
