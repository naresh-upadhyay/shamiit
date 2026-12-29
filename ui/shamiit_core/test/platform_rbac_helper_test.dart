import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shamiit_core/shamiit_core.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('PlatformRbacHelper granular CRUD, tab & deny precedence', () {
    test('read-only permission grants read & view tab but denies create/update/delete & other tabs', () {
      const perms = <String>{
        'platform.roles.read',
        'platform.roles.crud.read',
        'platform.roles.tab.roles.view',
        'platform.vault.read',
        'platform.vault.crud.read',
      };

      expect(
        PlatformRbacHelper.hasPermission('platform.roles.read', permissions: perms),
        isTrue,
      );
      expect(
        PlatformRbacHelper.hasPermission('platform.roles.crud.read', permissions: perms),
        isTrue,
      );
      expect(
        PlatformRbacHelper.hasPermission('platform.roles.tab.roles.view', permissions: perms),
        isTrue,
      );

      // Write operations must remain false for read-only role
      expect(
        PlatformRbacHelper.hasPermission('platform.roles.crud.create', permissions: perms),
        isFalse,
      );
      expect(
        PlatformRbacHelper.hasPermission('platform.roles.crud.update', permissions: perms),
        isFalse,
      );
      expect(
        PlatformRbacHelper.hasPermission('platform.roles.crud.delete', permissions: perms),
        isFalse,
      );
      expect(
        PlatformRbacHelper.hasPermission('platform.roles.tab.assign_permissions.view', permissions: perms),
        isFalse,
      );
      expect(
        PlatformRbacHelper.hasPermission('platform.vault.feature.reveal', permissions: perms),
        isFalse,
      );
    });

    test('explicit deny overrides wildcard/manage and role permissions', () {
      const perms = <String>{
        'platform.roles.manage',
        'platform.subscriptions.manage',
        'platform.vault.manage',
      };
      const denied = <String>{
        'platform.roles.crud.delete',
        'platform.roles.tab.assign_permissions.view',
        'platform.vault.feature.reveal',
      };

      expect(
        PlatformRbacHelper.hasPermission('platform.roles.crud.create',
            permissions: perms, denied: denied),
        isTrue,
      );
      expect(
        PlatformRbacHelper.hasPermission('platform.roles.crud.delete',
            permissions: perms, denied: denied),
        isFalse,
      );
      expect(
        PlatformRbacHelper.hasPermission('platform.roles.tab.assign_permissions.view',
            permissions: perms, denied: denied),
        isFalse,
      );
      expect(
        PlatformRbacHelper.hasPermission('platform.vault.feature.reveal',
            permissions: perms, denied: denied),
        isFalse,
      );
    });

    test('canAccessRoute enforces per-tab ?tab=N permissions and resolves firstPermittedTabQueryRoute', () {
      const perms = <String>{
        'platform.roles.read',
        'platform.roles.crud.read',
        'platform.roles.tab.assign_permissions.view',
      };
      const denied = <String>{
        'platform.roles.tab.roles.view',
      };

      // Can access tab=2 (Assign Permissions), cannot access tab=0 (Roles) or tab=4 (User Overrides)
      expect(
        PlatformRbacHelper.canAccessRoute(
          '/platform/roles',
          queryParams: const {'tab': '2'},
          permissions: perms,
          denied: denied,
        ),
        isTrue,
      );
      expect(
        PlatformRbacHelper.canAccessRoute(
          '/platform/roles',
          queryParams: const {'tab': '0'},
          permissions: perms,
          denied: denied,
        ),
        isFalse,
      );
      expect(
        PlatformRbacHelper.firstPermittedTabQueryRoute(
          '/platform/roles',
          permissions: perms,
          denied: denied,
        ),
        '/platform/roles?tab=2',
      );
    });

    test('firstPermittedRoute routes newly granted non-dashboard user to their permitted screen instead of /platform/dashboard', () {
      const perms = <String>{
        'platform.vault.read',
        'platform.vault.crud.read',
      };

      expect(
        PlatformRbacHelper.canAccessRoute('/platform/dashboard', permissions: perms),
        isFalse,
      );
      expect(
        PlatformRbacHelper.canAccessRoute('/platform/vault', permissions: perms),
        isTrue,
      );
      expect(
        PlatformRbacHelper.firstPermittedRoute(permissions: perms),
        '/platform/vault',
      );
    });

    test('firstPermittedRoute resolves non-first subscreen/subtab routes when only those tabs are granted', () {
      expect(
        PlatformRbacHelper.firstPermittedRoute(
          permissions: const {'platform.compliance.tab.data_requests.view'},
        ),
        '/platform/compliance/data-requests',
      );
      expect(
        PlatformRbacHelper.firstPermittedRoute(
          permissions: const {'platform.work.tab.sprints.view'},
        ),
        '/platform/work/sprints',
      );
      expect(
        PlatformRbacHelper.firstPermittedRoute(
          permissions: const {'platform.subscriptions.tab.coupons.view'},
        ),
        '/platform/subscriptions?tab=3',
      );
    });
  });

  testWidgets('PlatformTabBar hides unpermitted tabs and dispatches original tab index on tap', (tester) async {
    int? tappedIndex;
    final ctrl = TabController(length: 4, vsync: const TestVSync(), initialIndex: 2);
    addTearDown(ctrl.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PlatformTabBar(
            controller: ctrl,
            tabs: const [
              PlatformTabItem('Roles'),
              PlatformTabItem('Role Hierarchy'),
              PlatformTabItem('Assign Permissions'),
              PlatformTabItem('Drafted Permissions'),
            ],
            visibleIndices: const [2, 3],
            onTap: (idx) => tappedIndex = idx,
          ),
        ),
      ),
    );

    expect(find.text('Roles'), findsNothing);
    expect(find.text('Role Hierarchy'), findsNothing);
    expect(find.text('Assign Permissions'), findsOneWidget);
    expect(find.text('Drafted Permissions'), findsOneWidget);

    await tester.tap(find.text('Drafted Permissions'));
    await tester.pumpAndSettle();
    expect(tappedIndex, 3);
  });
}
