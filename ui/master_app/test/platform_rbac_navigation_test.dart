import 'dart:convert';
import 'dart:ui' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shamiit_core/shamiit_core.dart';
import 'package:master_shamiit_com/platform/platform_providers.dart';
import 'package:master_shamiit_com/platform/platform_shell_screen.dart';

class _FixedPlatformAuthNotifier extends PlatformAuthNotifier {
  _FixedPlatformAuthNotifier(PlatformAuthState initial) : super() {
    state = initial;
  }

  @override
  Future<void> restore() async {}
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('PlatformAuthState RBAC routing & CRUD helpers', () {
    test('read-only user with only Assign Permissions tab gets redirected to /platform/roles?tab=2', () {
      const auth = PlatformAuthState(
        isAuthenticated: true,
        token: 'tok',
        permissions: {
          'platform.roles.read',
          'platform.roles.crud.read',
          'platform.roles.tab.assign_permissions.view',
        },
        deniedPermissions: {
          'platform.roles.tab.roles.view',
          'platform.roles.crud.create',
        },
        user: {
          'id': 'u-roles-ro',
          'email': 'roles-ro@shamiit.com',
          'is_platform_owner': false,
        },
      );

      expect(auth.canAccessPlatformRoute('/platform/dashboard'), isFalse);
      expect(auth.canAccessPlatformRoute('/platform/roles', queryParams: const {'tab': '0'}), isFalse);
      expect(auth.canAccessPlatformRoute('/platform/roles', queryParams: const {'tab': '2'}), isTrue);
      expect(auth.firstPermittedTabRoute('/platform/roles'), '/platform/roles?tab=2');
      expect(auth.firstPermittedRoute, '/platform/roles?tab=2');

      expect(auth.canReadModule('roles'), isTrue);
      expect(auth.canCreateModule('roles'), isFalse);
      expect(auth.canUpdateModule('roles'), isFalse);
      expect(auth.canDeleteModule('roles'), isFalse);
    });
  });

  group('PlatformShellScreen left nav <-> tab sync & sidebar filtering', () {
    testWidgets('highlights Assign Permissions on /platform/roles?tab=2 and hides unpermitted tabs/modules', (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      SharedPreferences.setMockInitialValues({
        'platform_auth_token': 'test.jwt.token',
        'platform_user_json': jsonEncode({
          'id': 'u-limited',
          'email': 'limited@shamiit.com',
          'full_name': 'Limited Staff',
          'is_platform_owner': false,
        }),
      });

      const limitedAuth = PlatformAuthState(
        isAuthenticated: true,
        token: 'test.jwt.token',
        permissions: {
          'platform.roles.read',
          'platform.roles.crud.read',
          'platform.roles.tab.roles.view',
          'platform.roles.tab.assign_permissions.view',
          'platform.roles.tab.drafted_permissions.view',
        },
        deniedPermissions: {
          'platform.roles.tab.hierarchy.view',
          'platform.roles.tab.user_overrides.view',
          'platform.vault.read',
        },
        user: {
          'id': 'u-limited',
          'email': 'limited@shamiit.com',
          'full_name': 'Limited Staff',
          'is_platform_owner': false,
        },
      );

      syncAdminTabUrl('/platform/roles', 2);

      final router = GoRouter(
        initialLocation: '/platform/roles?tab=2',
        routes: [
          ShellRoute(
            builder: (context, state, child) => PlatformShellScreen(child: child),
            routes: [
              GoRoute(
                path: '/platform/roles',
                builder: (context, state) => Text('Tab=${state.uri.queryParameters['tab'] ?? '0'}'),
              ),
            ],
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            platformAuthProvider.overrideWith(
              (ref) => _FixedPlatformAuthNotifier(limitedAuth),
            ),
          ],
          child: MaterialApp.router(
            theme: buildMasterTheme(brightness: Brightness.light),
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Permitted sub-items under Roles & Permissions appear; denied ones & Vault Secrets are hidden
      expect(find.text('Roles & Permissions'), findsWidgets);
      expect(find.text('Roles'), findsOneWidget);
      expect(find.text('Assign Permissions'), findsOneWidget);
      expect(find.text('Drafted Permissions'), findsOneWidget);
      expect(find.text('Role Hierarchy'), findsNothing);
      expect(find.text('User Overrides'), findsNothing);
      expect(find.text('Vault Secrets'), findsNothing);

      // Left sidebar highlights Assign Permissions (FontWeight.w700) and NOT Roles (FontWeight.w500)
      final assignText = tester.widget<Text>(find.text('Assign Permissions'));
      final rolesText = tester.widget<Text>(find.text('Roles'));
      expect(assignText.style?.fontWeight, FontWeight.w700);
      expect(rolesText.style?.fontWeight, FontWeight.w500);

      // Switching tab via syncAdminTabUrl + dispatchTabChanged updates left sidebar highlight to Drafted Permissions
      syncAdminTabUrl('/platform/roles', 3);
      dispatchTabChanged();
      await tester.pumpAndSettle();

      final draftedAfter = tester.widget<Text>(find.text('Drafted Permissions'));
      final assignAfter = tester.widget<Text>(find.text('Assign Permissions'));
      expect(draftedAfter.style?.fontWeight, FontWeight.w700);
      expect(assignAfter.style?.fontWeight, FontWeight.w500);
    });

    testWidgets('highlights Coupons & Discounts (and not Partner Subscriptions) on /platform/subscriptions?tab=3', (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      const subAuth = PlatformAuthState(
        isAuthenticated: true,
        token: 'tok-subs',
        permissions: {
          'platform.subscriptions.read',
          'platform.subscriptions.tab.subscriptions.view',
          'platform.subscriptions.tab.coupons.view',
        },
        user: {
          'id': 'u-subs',
          'email': 'subs@shamiit.com',
          'full_name': 'Subs Staff',
          'is_platform_owner': false,
        },
      );

      syncAdminTabUrl('/platform/subscriptions', 3);

      final router = GoRouter(
        initialLocation: '/platform/subscriptions?tab=3',
        routes: [
          ShellRoute(
            builder: (context, state, child) => PlatformShellScreen(child: child),
            routes: [
              GoRoute(
                path: '/platform/subscriptions',
                builder: (context, state) => Text('SubsTab=${state.uri.queryParameters['tab'] ?? '1'}'),
              ),
            ],
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            platformAuthProvider.overrideWith((ref) => _FixedPlatformAuthNotifier(subAuth)),
          ],
          child: MaterialApp.router(
            theme: buildMasterTheme(brightness: Brightness.light),
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Coupons & Discounts'), findsOneWidget);
      expect(find.text('Partner Subscriptions'), findsOneWidget);
      expect(find.text('Partner Licensing Plans'), findsNothing);
      expect(find.text('Billing & Invoices'), findsNothing);

      final couponsText = tester.widget<Text>(find.text('Coupons & Discounts'));
      final subsText = tester.widget<Text>(find.text('Partner Subscriptions'));
      expect(couponsText.style?.fontWeight, FontWeight.w700);
      expect(subsText.style?.fontWeight, FontWeight.w500);
    });

    testWidgets('renders logical sidebar sections, Fold/Open Sections toggle, and Pinned shortcuts', (tester) async {
      tester.view.physicalSize = const Size(1440, 960);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      SharedPreferences.setMockInitialValues({
        'platform_auth_token': 'test.jwt.token',
        'platform_user_json': jsonEncode({
          'id': 'u-owner',
          'email': 'owner@shamiit.com',
          'full_name': 'Platform Owner',
          'is_platform_owner': true,
        }),
      });

      const ownerAuth = PlatformAuthState(
        isAuthenticated: true,
        token: 'test.jwt.token',
        isPlatformOwner: true,
        permissions: {'*'},
        user: {
          'id': 'u-owner',
          'email': 'owner@shamiit.com',
          'full_name': 'Platform Owner',
          'is_platform_owner': true,
        },
      );

      final router = GoRouter(
        initialLocation: '/platform/contact-queries',
        routes: [
          ShellRoute(
            builder: (context, state, child) => PlatformShellScreen(child: child),
            routes: [
              GoRoute(
                path: '/platform/contact-queries',
                builder: (_, __) => const Center(child: Text('Queries Body')),
              ),
              GoRoute(
                path: '/platform/dashboard',
                builder: (_, __) => const Center(child: Text('Overview Body')),
              ),
            ],
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            platformAuthProvider.overrideWith((ref) => _FixedPlatformAuthNotifier(ownerAuth)),
          ],
          child: MaterialApp.router(
            theme: buildMasterTheme(brightness: Brightness.light),
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Verify clean domain section headers & logical grouping
      expect(find.text('WORKSPACE & COMMAND'), findsOneWidget);
      expect(find.text('TEAM & COLLABORATION'), findsOneWidget);
      expect(find.text('WEBSITE, LEADS & GROWTH'), findsOneWidget);
      expect(find.text('PARTNERS & ECOSYSTEM'), findsOneWidget);
      expect(find.text('Fold Sections'), findsOneWidget);

      // Fold Sections collapses inactive sections while keeping active section open
      await tester.tap(find.text('Fold Sections'));
      await tester.pumpAndSettle();
      expect(find.text('Open Sections'), findsOneWidget);
      expect(find.text('Website Inquiries'), findsWidgets);
      expect(find.text('Live Chat Concierge'), findsOneWidget);
      expect(find.text('Website CMS & Careers'), findsOneWidget);
      expect(find.text('Company Overview'), findsNothing);

      // Restore sections
      await tester.tap(find.text('Open Sections'));
      await tester.pumpAndSettle();
      expect(find.text('Company Overview'), findsOneWidget);
      expect(find.text('PINNED'), findsNothing);

      // Hover Website Inquiries tile & pin it to top
      final inqTile = find.text('Website Inquiries').first;
      final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await gesture.addPointer(location: tester.getCenter(inqTile));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.star_outline_rounded).first);
      await tester.pumpAndSettle();
      expect(find.text('PINNED'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
