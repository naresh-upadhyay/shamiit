import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shamiit_core/widgets/master_ui_kit.dart';
import 'package:master_shamiit_com/app_router.dart';
import 'package:master_shamiit_com/platform/platform_providers.dart';

void main() {
  testWidgets(
    'Real Chrome DDC/Web sequentially loads every deferred route without deferred import errors',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      SharedPreferences.setMockInitialValues({
        'platform_auth_token': 'chrome.e2e.jwt.token',
        'platform_user_json': jsonEncode({
          'id': 'u-owner-1',
          'email': 'owner@shamiit.com',
          'full_name': 'SHAMIIT Owner',
          'role': 'company_owner',
          'is_platform_owner': true,
          'permissions': ['*'],
        }),
      });

      final container = ProviderContainer();
      addTearDown(container.dispose);

      // Pump router directly; ignore background 401/network errors from unmocked HTTP in browser
      String currentRoute = '/';
      final origOnError = FlutterError.onError;
      final capturedErrors = <String>[];
      FlutterError.onError = (details) {
        final s = details.toString();
        if (s.contains('was not loaded') ||
            s.contains('Deferred') ||
            s.contains('overflowed')) {
          capturedErrors.add('[$currentRoute] $s');
        }
        origOnError?.call(details);
      };
      addTearDown(() => FlutterError.onError = origOnError);

      final router = container.read(masterRouterProvider);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(
            theme: buildMasterTheme(brightness: Brightness.light),
            routerConfig: router,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 250));

      // Seed authenticated state after initial boot so /platform/* stays mounted
      await container.read(platformAuthProvider.notifier).syncFromMasterLogin(
        'chrome.e2e.jwt.token',
        {
          'id': 'u-owner-1',
          'email': 'owner@shamiit.com',
          'full_name': 'SHAMIIT Owner',
          'role': 'company_owner',
          'is_platform_owner': true,
          'permissions': ['*'],
        },
      );
      await tester.pump(const Duration(milliseconds: 100));

      final routesToVisit = <String>[
        '/',
        '/solutions',
        '/products',
        '/store',
        '/industries',
        '/portfolio',
        '/about',
        '/careers',
        '/contact',
        '/book-a-meeting',
        '/start-a-project',
        '/privacy-policy',
        '/faq',
        '/blog',
        '/announcements',
        '/nonexistent-404-route',
        '/platform/dashboard',
        '/platform/contact-queries',
        '/platform/live-chat',
        '/platform/hr/overview',
        '/platform/hr/recruitment',
        '/platform/hr/onboarding',
        '/platform/hr/training',
        '/platform/hr/policies',
        '/platform/finance',
        '/platform/institutes',
        '/platform/domains',
        '/platform/subscriptions',
        '/platform/analytics',
        '/platform/identity',
        '/platform/payment-bridge',
        '/platform/sms-gateway',
        '/platform/website',
        '/platform/system-config',
        '/platform/users',
        '/platform/roles',
        '/platform/audit-logs',
        '/platform/leaderboard?tab=rankings',
        '/platform/profile',
        '/platform/documents',
        '/platform/backups',
        '/platform/compliance/documents',
        '/platform/infra',
        '/platform/apis',
        '/platform/lookups',
        '/platform/announcements',
        '/platform/notifications',
        '/platform/calendar',
        '/platform/messages',
        '/platform/ai-chat',
        '/platform/tickets',
        '/platform/support-sessions',
        '/platform/vault',
        '/platform/work/board',
      ];

      for (final route in routesToVisit) {
        currentRoute = route;
        router.go(route);
        // Pump enough frames for async deferred JS chunk fetch + FutureBuilder completion
        for (int i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 150));
        }
        final ex = tester.takeException();
        if (ex != null) {
          final s = ex.toString();
          if (s.contains('was not loaded') || s.contains('Deferred')) {
            fail('Deferred load error on $route: $s');
          }
        }
      }

      expect(capturedErrors, isEmpty);
    },
  );
}
