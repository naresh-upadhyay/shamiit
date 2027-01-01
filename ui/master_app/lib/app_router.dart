import 'dart:async' show unawaited;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shamiit_core/providers/auth_provider.dart' show authProvider;
import 'package:shamiit_core/providers/master_auth_provider.dart' show MasterAuthState, masterAuthProvider;
import 'package:shamiit_core/providers/permission_provider.dart' show PlatformRbacHelper;
import 'package:shamiit_core/services/api_service.dart' show ApiService;
import 'package:shamiit_core/utils/tab_url_sync.dart' show clearSyncedTabsExcept, getLastSyncedTab;
import 'package:master_shamiit_com/platform/platform_providers.dart';
import 'package:master_shamiit_com/widgets/deferred_screen.dart';
import 'package:master_shamiit_com/platform/deferred_core_screens.dart' deferred as d_core;
import 'package:master_shamiit_com/platform/deferred_platform_screens.dart' deferred as d_plat;
import 'screens/public/company_home_screen.dart';
import 'screens/public/deferred_public_site.dart' deferred as d_pub_site;
import 'screens/public/partner_onboarding/partner_onboarding.dart' deferred as d_partner_onb;
import 'screens/auth/deferred_auth_screens.dart' deferred as d_login;

final masterRootNavigatorKey = GlobalKey<NavigatorState>(debugLabel: 'masterRoot');
final platformShellKey = GlobalKey<NavigatorState>(debugLabel: 'platformShell');

class _MasterRouterNotifier extends ChangeNotifier {
  final Ref _ref;
  String _lastSig = '';

  _MasterRouterNotifier(this._ref) {
    _lastSig = _computeSig(
      _ref.read(platformAuthProvider),
      _ref.read(masterAuthProvider),
    );
    _ref.listen<PlatformAuthState>(platformAuthProvider, (_, next) {
      _maybeNotify(next, _ref.read(masterAuthProvider));
    });
    _ref.listen<MasterAuthState>(masterAuthProvider, (_, next) {
      _maybeNotify(_ref.read(platformAuthProvider), next);
    });
  }

  String _computeSig(PlatformAuthState p, MasterAuthState m) {
    final pPerms = List<String>.from(p.permissions)..sort();
    final mPerms = List<String>.from(m.permissions)..sort();
    return [
      p.isAuthenticated,
      p.isLoading,
      p.isPlatformOwner,
      p.user?['id']?.toString() ?? '',
      p.user?['role']?.toString() ?? '',
      pPerms.join(','),
      m.isAuthenticated,
      m.isCompanyOwner,
      m.user?['id']?.toString() ?? '',
      m.user?['role']?.toString() ?? '',
      mPerms.join(','),
    ].join('|');
  }

  void _maybeNotify(PlatformAuthState p, MasterAuthState m) {
    final sig = _computeSig(p, m);
    if (sig != _lastSig) {
      _lastSig = sig;
      notifyListeners();
    }
  }
}

final masterRouterProvider = Provider<GoRouter>((ref) {
  final notifier = _MasterRouterNotifier(ref);

  return GoRouter(
    navigatorKey: masterRootNavigatorKey,
    initialLocation: '/',
    refreshListenable: notifier,
    redirect: (context, state) {
      final pAuth = ref.read(platformAuthProvider);
      final mAuth = ref.read(masterAuthProvider);
      final isAuth = pAuth.isAuthenticated || mAuth.isAuthenticated;
      final path = state.uri.path;
      final cleanPath = (path.length > 1 && path.endsWith('/'))
          ? path.replaceAll(RegExp(r'/+$'), '')
          : path;

      if (state.uri.scheme == 'shamiit-master' ||
          cleanPath == '/oauth-callback') {
        return isAuth ? '/platform/dashboard' : '/login';
      }

      ApiService.isPlatformMode = true;
      if (pAuth.user != null) {
        ApiService.platformUser = pAuth.user;
      } else if (mAuth.user != null) {
        ApiService.platformUser = mAuth.user;
      }

      const publicAuthPaths = {
        '/',
        '/solutions',
        '/products',
        '/industries',
        '/portfolio',
        '/about',
        '/contact',
        '/book-a-meeting',
        '/careers',
        '/start-a-project',
        '/service',
        '/software-development',
        '/game-development',
        '/apna-school',
        '/meri-gym',
        '/apni-coaching',
        '/school-erp',
        '/kisan-mitra',
        '/offcampuscareer',
        '/parth-ai',
        '/desktop-games',
        '/kisan-mitra-moat',
        '/apni-coaching-product-key',
        '/apni-coaching-product-key-2',
        '/meri-gym-national-product-key',
        '/meri-gym-global-activation-key',
        '/apna-school-lifetime-license-activation-key-official-product',
        '/shop',
        '/store',
        '/cart',
        '/checkout',
        '/faq',
        '/blog',
        '/announcements',
        '/testimonial',
        '/privacy-policy',
        '/app-privacy-policy',
        '/terms-of-service',
        '/refund-policy',
        '/disclaimer',
        '/generative-ai-adoption-in-indian-smes-where-it-pays-back-and-where-it-does-not',
        '/open-source-stack-for-indian-msmes-building-a-full-digital-backbone-under-rs-10000-per-month',
        '/beyond-graphics-how-ai-is-changing-game-design-testing-and-player-retention',
        '/low-code-no-code-in-2026-faster-apps-without-losing-control',
        '/ai-native-development-why-ai-as-an-add-on-is-already-obsolete',
        '/agentic-ai-how-autonomous-ai-agents-are-rewriting-the-software-development-lifecycle',
        '/top-15-benefits-of-school-erp-software-in-2026',
        '/shamiit-at-lead-with-cloud-advancing-digital-transformation-together',
        '/why-schools-need-erp-in-2026',
        '/the-ultimate-smart-erp-solution-for-schools-colleges-institutes-edushamiit',
        '/10-leadership-qualities-that-define-vinay-prem-upadhyay-the-execution-driven-ceo-of-shamiit',
        '/shamiit-leadership-team-founders-of-shami-innovation-and-technologies-llp',
        '/shamiit-story-how-shami-innovation-and-technologies-llp-built-a-self-funded-business-ecosystem-from-scratch',
        '/activate-partner',
        '/edushamiit',
        '/edushamiit-features',
        '/features',
        '/partner-program',
        '/partner/activate',
        '/partner/onboarding/personal-details',
        '/partner/onboarding/financial-details',
        '/partner/onboarding/zone-selection',
        '/partner/onboarding/payment',
        '/partner/onboarding/success',
        '/partner/onboarding/loan-submitted',
        '/partner/application/track',
        '/forgot-password',
        '/otp-verification',
        '/reset-password',
        '/password-reset-success',
        '/platform/login',
        '/platform/forgot-password',
        '/platform/otp-verification',
        '/platform/reset-password',
        '/platform/password-reset-success',
      };
      if (cleanPath != path) {
        final q = state.uri.hasQuery ? '?${state.uri.query}' : '';
        final f = state.uri.hasFragment ? '#${state.uri.fragment}' : '';
        return '$cleanPath$q$f';
      }
      clearSyncedTabsExcept(cleanPath);
      const publicAliases = <String, String>{
        '/book-meeting': '/book-a-meeting',
        '/book': '/book-a-meeting',
        '/start-project': '/start-a-project',
        '/terms': '/terms-of-service',
        '/terms-and-conditions': '/terms-of-service',
        '/privacy': '/privacy-policy',
        '/refund': '/refund-policy',
        '/refunds': '/refund-policy',
        '/about-us': '/about',
        '/contact-us': '/contact',
        '/blogs': '/blog',
        '/announcement': '/announcements',
        '/faqs': '/faq',
        '/my-account': '/login',
        '/category/products': '/products',
        '/category/software-development-it-rd': '/solutions',
        '/category/business': '/blog',
        '/category/research-desk': '/blog',
        '/category/uncategorized': '/blog',
      };
      final aliasedTarget = publicAliases[cleanPath];
      if (aliasedTarget != null) {
        final q = state.uri.hasQuery ? '?${state.uri.query}' : '';
        final f = state.uri.hasFragment ? '#${state.uri.fragment}' : '';
        return '$aliasedTarget$q$f';
      }
      if (cleanPath.startsWith('/category/')) {
        return '/blog';
      }
      final decodedLower = Uri.decodeFull(cleanPath).toLowerCase();
      const openSourceCanonical =
          '/open-source-stack-for-indian-msmes-building-a-full-digital-backbone-under-rs-10000-per-month';
      if (decodedLower.startsWith('/open-source-stack-for-indian-msmes') &&
          cleanPath != openSourceCanonical) {
        return openSourceCanonical;
      }
      if (cleanPath == '/platform/login') {
        final q = state.uri.hasQuery ? '?${state.uri.query}' : '';
        if (!isAuth) return '/login$q';
        return pAuth.isAuthenticated ? pAuth.firstPermittedRoute : '/platform/dashboard';
      }
      if (cleanPath == '/platform/forgot-password' ||
          cleanPath == '/platform/otp-verification' ||
          cleanPath == '/platform/reset-password' ||
          cleanPath == '/platform/password-reset-success') {
        final canonical = cleanPath.replaceFirst('/platform', '');
        final q = state.uri.hasQuery ? '?${state.uri.query}' : '';
        return '$canonical$q';
      }
      if (cleanPath == '/login') {
        if (!isAuth) return null;
        return pAuth.isAuthenticated ? pAuth.firstPermittedRoute : '/platform/dashboard';
      }
      if (cleanPath.isEmpty ||
          publicAuthPaths.contains(cleanPath) ||
          cleanPath.startsWith('/edushamiit-features/') ||
          cleanPath.startsWith('/features/') ||
          cleanPath.startsWith('/product/') ||
          cleanPath.startsWith('/blog/') ||
          cleanPath.startsWith('/announcements/') ||
          cleanPath.contains('open-source-stack-for-indian-msmes')) {
        return null;
      }

      // Compat aliases from legacy /console/* routes to exact EduSHAMIIT /platform/* shell routes
      if (path == '/console' || path == '/console/dashboard') return '/platform/dashboard';
      if (path == '/console/partners') return '/platform/institutes';
      if (path == '/console/domains') return '/platform/domains';
      if (path == '/console/billing' || path == '/console/plans') return '/platform/subscriptions';
      if (path == '/console/analytics') return '/platform/analytics';
      if (path == '/console/support-sessions') return '/platform/support-sessions';
      if (path == '/console/tickets') return '/platform/tickets';
      if (path == '/console/infra') return '/platform/infra';
      if (path == '/console/lookups') return '/platform/lookups';
      if (path == '/console/ai-chat') return '/platform/ai-chat';
      if (path == '/console/messages') return '/platform/messages';
      if (path == '/console/calendar') return '/platform/calendar';
      if (path == '/console/profile') return '/platform/profile';
      if (path == '/console/work') return '/platform/work/board';
      if (path == '/console/leaderboard') return '/platform/leaderboard';
      if (path == '/console/hr') return '/platform/hr/overview';
      if (path == '/console/contact-queries') return '/platform/contact-queries';
      if (path == '/console/vault') return '/platform/vault';
      if (path == '/console/users') return '/platform/users';
      if (path == '/console/roles') return '/platform/roles';
      if (path == '/console/audit-logs') return '/platform/audit-logs';
      if (path == '/console/announcements') return '/platform/announcements';
      if (path == '/console/notifications') return '/platform/notifications';
      if (path == '/console/compliance') return '/platform/compliance/documents';
      if (path == '/console/backups') return '/platform/backups';
      if (path == '/console/config') return '/platform/config';
      final qs = state.uri.hasQuery ? '?${state.uri.query}' : '';
      if (path.startsWith('/console/')) {
        return '${path.replaceFirst('/console/', '/platform/')}$qs';
      }
      if (path == '/admin/approvals') return '/platform/approvals$qs';
      if (path == '/admin/attendance') return '/platform/hr/attendance$qs';
      if (path == '/admin/calendar') return '/platform/calendar$qs';
      if (path == '/admin/documents') return '/platform/documents$qs';
      if (path == '/admin/finance') return '/platform/finance$qs';
      if (path == '/admin/leaderboard' || path == '/admin/leaderboard-xp') {
        return '/platform/leaderboard$qs';
      }
      if (path == '/admin/notices') return '/platform/announcements$qs';
      if (path == '/admin/space-booking') {
        final merged = Map<String, String>.from(state.uri.queryParameters);
        merged.putIfAbsent('tab', () => '2');
        return Uri(path: '/platform/offices', queryParameters: merged)
            .toString();
      }
      if (path == '/admin/work') return '/platform/work/board$qs';
      if (path.startsWith('/admin/hr/')) {
        return '${path.replaceFirst('/admin/hr/', '/platform/hr/')}$qs';
      }

      if (!isAuth && (path.startsWith('/platform') || path.startsWith('/meet'))) {
        return '/login';
      }
      if (isAuth && path.startsWith('/platform/')) {
        // Wait cleanly if auth restore/login is still populating permissions
        if (pAuth.isLoading || mAuth.isLoading) return null;

        final isOwner = (pAuth.isAuthenticated && pAuth.isPlatformOwner) ||
            (mAuth.isAuthenticated && mAuth.isCompanyOwner);
        final effectivePerms = pAuth.isAuthenticated
            ? pAuth.permissions
            : mAuth.permissions;
        final effectiveDenied = pAuth.isAuthenticated
            ? pAuth.deniedPermissions
            : mAuth.deniedPermissions;

        // If user hit a specific ?tab=N they are NOT authorized to view, redirect to the
        // first permitted tab on that screen or their first permitted platform route.
        final allowed = PlatformRbacHelper.canAccessRoute(
          cleanPath,
          queryParams: state.uri.queryParameters,
          permissions: effectivePerms,
          denied: effectiveDenied,
          isOwner: isOwner,
        );
        if (!allowed) {
          // If cached session denies this route, verify against fresh /platform/auth/me in background
          // so newly granted permissions don't keep redirecting a logged-in user.
          if (pAuth.isAuthenticated) {
            unawaited(ref.read(platformAuthProvider.notifier).refreshIdentity());
          }
          if (state.uri.queryParameters.containsKey('tab')) {
            final baseAllowed = PlatformRbacHelper.canAccessRoute(
              cleanPath,
              permissions: effectivePerms,
              denied: effectiveDenied,
              isOwner: isOwner,
            );
            if (baseAllowed) {
              final tabFallback = PlatformRbacHelper.firstPermittedTabQueryRoute(
                cleanPath,
                permissions: effectivePerms,
                denied: effectiveDenied,
                isOwner: isOwner,
              );
              if (tabFallback != null && tabFallback != state.uri.toString()) {
                return tabFallback;
              }
            }
          }
          final fallback = PlatformRbacHelper.firstPermittedRoute(
            permissions: effectivePerms,
            denied: effectiveDenied,
            isOwner: isOwner,
          );
          if (cleanPath != fallback) {
            return fallback;
          }
        }
      }
      return null;
    },
    routes: [
      GoRoute(
        path: '/',
        pageBuilder: (_, state) => NoTransitionPage(
          key: state.pageKey,
          child: const CompanyHomeScreen(),
        ),
      ),
      GoRoute(
        path: '/solutions',
        pageBuilder: (_, state) => NoTransitionPage(key: state.pageKey, child: DeferredScreen(
          key: const ValueKey('def_d_pub_sol_1'),
          chunkId: 'd_pub_site',
          loader: d_pub_site.loadLibrary,
          builder: (_) => d_pub_site.SolutionsScreen(mode: 'solutions'),
        )),
      ),
      GoRoute(
        path: '/service',
        pageBuilder: (_, state) => NoTransitionPage(key: state.pageKey, child: DeferredScreen(
          key: const ValueKey('def_d_pub_sol_2'),
          chunkId: 'd_pub_site',
          loader: d_pub_site.loadLibrary,
          builder: (_) => d_pub_site.SolutionsScreen(mode: 'service'),
        )),
      ),
      GoRoute(
        path: '/software-development',
        pageBuilder: (_, state) => NoTransitionPage(key: state.pageKey, child: DeferredScreen(
          key: const ValueKey('def_d_pub_sol_3'),
          chunkId: 'd_pub_site',
          loader: d_pub_site.loadLibrary,
          builder: (_) => d_pub_site.SolutionsScreen(
            initialCategory: 'core-software',
            pageTitleOverride: 'Software',
            mode: 'software',
          ),
        )),
      ),
      GoRoute(
        path: '/game-development',
        pageBuilder: (_, state) => NoTransitionPage(key: state.pageKey, child: DeferredScreen(
          key: const ValueKey('def_d_pub_sol_4'),
          chunkId: 'd_pub_site',
          loader: d_pub_site.loadLibrary,
          builder: (_) => d_pub_site.SolutionsScreen(
            initialCategory: 'gaming',
            pageTitleOverride: 'Game & Interactive',
            mode: 'gaming',
          ),
        )),
      ),
      GoRoute(
        path: '/products',
        pageBuilder: (_, state) => NoTransitionPage(key: state.pageKey, child: DeferredScreen(
          key: const ValueKey('def_d_pub_prod_5'),
          chunkId: 'd_pub_site',
          loader: d_pub_site.loadLibrary,
          builder: (_) => d_pub_site.ProductsScreen(),
        )),
      ),
      GoRoute(
        path: '/product/:slug',
        pageBuilder: (_, state) => NoTransitionPage(key: state.pageKey, child: DeferredScreen(
          key: const ValueKey('def_d_pub_prod_6'),
          chunkId: 'd_pub_site',
          loader: d_pub_site.loadLibrary,
          builder: (_) =>
              d_pub_site.ProductsScreen(productSlug: state.pathParameters['slug']),
        )),
      ),
      GoRoute(
        path: '/apna-school',
        pageBuilder: (_, state) => NoTransitionPage(key: state.pageKey, child: DeferredScreen(
          key: const ValueKey('def_d_pub_prod_7'),
          chunkId: 'd_pub_site',
          loader: d_pub_site.loadLibrary,
          builder: (_) => d_pub_site.ProductsScreen(productSlug: 'apna-school'),
        )),
      ),
      GoRoute(
        path: '/meri-gym',
        pageBuilder: (_, state) => NoTransitionPage(key: state.pageKey, child: DeferredScreen(
          key: const ValueKey('def_d_pub_prod_8'),
          chunkId: 'd_pub_site',
          loader: d_pub_site.loadLibrary,
          builder: (_) => d_pub_site.ProductsScreen(productSlug: 'meri-gym'),
        )),
      ),
      GoRoute(
        path: '/apni-coaching',
        pageBuilder: (_, state) => NoTransitionPage(key: state.pageKey, child: DeferredScreen(
          key: const ValueKey('def_d_pub_prod_9'),
          chunkId: 'd_pub_site',
          loader: d_pub_site.loadLibrary,
          builder: (_) => d_pub_site.ProductsScreen(productSlug: 'apni-coaching'),
        )),
      ),
      GoRoute(
        path: '/school-erp',
        pageBuilder: (_, state) => NoTransitionPage(key: state.pageKey, child: DeferredScreen(
          key: const ValueKey('def_d_pub_prod_10'),
          chunkId: 'd_pub_site',
          loader: d_pub_site.loadLibrary,
          builder: (_) => d_pub_site.ProductsScreen(productSlug: 'school-erp'),
        )),
      ),
      GoRoute(
        path: '/kisan-mitra',
        pageBuilder: (_, state) => NoTransitionPage(key: state.pageKey, child: DeferredScreen(
          key: const ValueKey('def_d_pub_prod_11'),
          chunkId: 'd_pub_site',
          loader: d_pub_site.loadLibrary,
          builder: (_) => d_pub_site.ProductsScreen(productSlug: 'kisan-mitra'),
        )),
      ),
      GoRoute(
        path: '/offcampuscareer',
        pageBuilder: (_, state) => NoTransitionPage(key: state.pageKey, child: DeferredScreen(
          key: const ValueKey('def_d_pub_prod_12'),
          chunkId: 'd_pub_site',
          loader: d_pub_site.loadLibrary,
          builder: (_) =>
              d_pub_site.ProductsScreen(productSlug: 'offcampuscareer'),
        )),
      ),
      GoRoute(
        path: '/parth-ai',
        pageBuilder: (_, state) => NoTransitionPage(key: state.pageKey, child: DeferredScreen(
          key: const ValueKey('def_d_pub_prod_13'),
          chunkId: 'd_pub_site',
          loader: d_pub_site.loadLibrary,
          builder: (_) => d_pub_site.ProductsScreen(productSlug: 'parth-ai'),
        )),
      ),
      GoRoute(
        path: '/desktop-games',
        pageBuilder: (_, state) => NoTransitionPage(key: state.pageKey, child: DeferredScreen(
          key: const ValueKey('def_d_pub_prod_14'),
          chunkId: 'd_pub_site',
          loader: d_pub_site.loadLibrary,
          builder: (_) => d_pub_site.ProductsScreen(productSlug: 'desktop-games'),
        )),
      ),
      GoRoute(
        path: '/apni-coaching-product-key',
        pageBuilder: (_, state) => NoTransitionPage(key: state.pageKey, child: DeferredScreen(
          key: const ValueKey('def_d_pub_prod_15'),
          chunkId: 'd_pub_site',
          loader: d_pub_site.loadLibrary,
          builder: (_) => d_pub_site.ProductsScreen(
              productSlug:
                  'apni-coaching-smart-coaching-institute-management-software'),
        )),
      ),
      GoRoute(
        path: '/apni-coaching-product-key-2',
        pageBuilder: (_, state) => NoTransitionPage(key: state.pageKey, child: DeferredScreen(
          key: const ValueKey('def_d_pub_prod_16'),
          chunkId: 'd_pub_site',
          loader: d_pub_site.loadLibrary,
          builder: (_) => d_pub_site.ProductsScreen(
              productSlug:
                  'apni-coaching-smart-coaching-institute-management-software'),
        )),
      ),
      GoRoute(
        path: '/meri-gym-national-product-key',
        pageBuilder: (_, state) => NoTransitionPage(key: state.pageKey, child: DeferredScreen(
          key: const ValueKey('def_d_pub_prod_17'),
          chunkId: 'd_pub_site',
          loader: d_pub_site.loadLibrary,
          builder: (_) => d_pub_site.ProductsScreen(
              productSlug: 'meri-gym-india-lifetime-license-key'),
        )),
      ),
      GoRoute(
        path: '/meri-gym-global-activation-key',
        pageBuilder: (_, state) => NoTransitionPage(key: state.pageKey, child: DeferredScreen(
          key: const ValueKey('def_d_pub_prod_18'),
          chunkId: 'd_pub_site',
          loader: d_pub_site.loadLibrary,
          builder: (_) => d_pub_site.ProductsScreen(
              productSlug:
                  'meri-gym-global-lifetime-product-license-international-edition'),
        )),
      ),
      GoRoute(
        path: '/apna-school-lifetime-license-activation-key-official-product',
        pageBuilder: (_, state) => NoTransitionPage(key: state.pageKey, child: DeferredScreen(
          key: const ValueKey('def_d_pub_prod_19'),
          chunkId: 'd_pub_site',
          loader: d_pub_site.loadLibrary,
          builder: (_) =>
              d_pub_site.ProductsScreen(productSlug: 'apna-school-lifetime-license'),
        )),
      ),
      GoRoute(
        path: '/kisan-mitra-moat',
        pageBuilder: (_, state) => NoTransitionPage(key: state.pageKey, child: DeferredScreen(
          key: const ValueKey('def_d_pub_prod_20'),
          chunkId: 'd_pub_site',
          loader: d_pub_site.loadLibrary,
          builder: (_) => d_pub_site.BlogDetailScreen(slug: 'kisan-mitra-moat'),
        )),
      ),
      GoRoute(
        path: '/shop',
        pageBuilder: (_, state) => NoTransitionPage(key: state.pageKey, child: DeferredScreen(
          key: const ValueKey('def_d_pub_shop_21'),
          chunkId: 'd_pub_site',
          loader: d_pub_site.loadLibrary,
          builder: (_) => d_pub_site.ShopStoreScreen(),
        )),
      ),
      GoRoute(
        path: '/store',
        pageBuilder: (_, state) => NoTransitionPage(key: state.pageKey, child: DeferredScreen(
          key: const ValueKey('def_d_pub_shop_22'),
          chunkId: 'd_pub_site',
          loader: d_pub_site.loadLibrary,
          builder: (_) => d_pub_site.ShopStoreScreen(),
        )),
      ),
      GoRoute(
        path: '/cart',
        pageBuilder: (_, state) => NoTransitionPage(key: state.pageKey, child: DeferredScreen(
          key: const ValueKey('def_d_pub_shop_23'),
          chunkId: 'd_pub_site',
          loader: d_pub_site.loadLibrary,
          builder: (_) => d_pub_site.CartCheckoutScreen(),
        )),
      ),
      GoRoute(
        path: '/checkout',
        pageBuilder: (_, state) => NoTransitionPage(key: state.pageKey, child: DeferredScreen(
          key: const ValueKey('def_d_pub_shop_24'),
          chunkId: 'd_pub_site',
          loader: d_pub_site.loadLibrary,
          builder: (_) => d_pub_site.CartCheckoutScreen(),
        )),
      ),
      GoRoute(
        path: '/faq',
        pageBuilder: (_, state) => NoTransitionPage(key: state.pageKey, child: DeferredScreen(
          key: const ValueKey('def_d_pub_prod_25'),
          chunkId: 'd_pub_site',
          loader: d_pub_site.loadLibrary,
          builder: (_) => d_pub_site.FaqPageScreen(),
        )),
      ),
      GoRoute(
        path: '/industries',
        pageBuilder: (_, state) => NoTransitionPage(key: state.pageKey, child: DeferredScreen(
          key: const ValueKey('def_d_pub_sol_26'),
          chunkId: 'd_pub_site',
          loader: d_pub_site.loadLibrary,
          builder: (_) => d_pub_site.IndustriesScreen(),
        )),
      ),
      GoRoute(
        path: '/portfolio',
        pageBuilder: (_, state) => NoTransitionPage(key: state.pageKey, child: DeferredScreen(
          key: const ValueKey('def_d_pub_sol_27'),
          chunkId: 'd_pub_site',
          loader: d_pub_site.loadLibrary,
          builder: (_) => d_pub_site.PortfolioScreen(),
        )),
      ),
      GoRoute(
        path: '/about',
        pageBuilder: (_, state) => NoTransitionPage(key: state.pageKey, child: DeferredScreen(
          key: const ValueKey('def_d_pub_prod_28'),
          chunkId: 'd_pub_site',
          loader: d_pub_site.loadLibrary,
          builder: (_) => d_pub_site.AboutScreen(),
        )),
      ),
      GoRoute(
        path: '/testimonial',
        pageBuilder: (_, state) => NoTransitionPage(key: state.pageKey, child: DeferredScreen(
          key: const ValueKey('def_d_pub_prod_29'),
          chunkId: 'd_pub_site',
          loader: d_pub_site.loadLibrary,
          builder: (_) => d_pub_site.AboutScreen(highlightDifferentiators: true),
        )),
      ),
      GoRoute(
        path: '/contact',
        pageBuilder: (_, state) => NoTransitionPage(key: state.pageKey, child: DeferredScreen(
          key: const ValueKey('def_d_pub_cnt_30'),
          chunkId: 'd_pub_site',
          loader: d_pub_site.loadLibrary,
          builder: (_) => d_pub_site.ContactScreen(),
        )),
      ),
      GoRoute(
        path: '/book-a-meeting',
        pageBuilder: (_, state) => NoTransitionPage(key: state.pageKey, child: DeferredScreen(
          key: const ValueKey('def_d_pub_cnt_31'),
          chunkId: 'd_pub_site',
          loader: d_pub_site.loadLibrary,
          builder: (_) => d_pub_site.BookMeetingScreen(
            initialPurpose: state.uri.queryParameters['purpose'],
            initialProduct: state.uri.queryParameters['product'],
            initialCategory: state.uri.queryParameters['category'],
            initialNotes: state.uri.queryParameters['notes'] ?? state.uri.queryParameters['topic'],
          ),
        )),
      ),
      GoRoute(
        path: '/careers',
        pageBuilder: (_, state) => NoTransitionPage(key: state.pageKey, child: DeferredScreen(
          key: const ValueKey('def_d_pub_car_32'),
          chunkId: 'd_pub_site',
          loader: d_pub_site.loadLibrary,
          builder: (_) => d_pub_site.CareersScreen(
            initialJobSlug: state.uri.queryParameters['job'],
          ),
        )),
      ),
      GoRoute(
        path: '/careers/jobs/:slug',
        redirect: (_, state) => '/careers?job=${Uri.encodeComponent(state.pathParameters['slug'] ?? '')}',
      ),
      GoRoute(
        path: '/start-a-project',
        pageBuilder: (_, state) => NoTransitionPage(key: state.pageKey, child: DeferredScreen(
          key: const ValueKey('def_d_pub_car_33'),
          chunkId: 'd_pub_site',
          loader: d_pub_site.loadLibrary,
          builder: (_) => d_pub_site.StartProjectScreen(),
        )),
      ),
      GoRoute(
        path: '/blog',
        pageBuilder: (_, state) => NoTransitionPage(key: state.pageKey, child: DeferredScreen(
          key: const ValueKey('def_d_pub_prod_34'),
          chunkId: 'd_pub_site',
          loader: d_pub_site.loadLibrary,
          builder: (_) => d_pub_site.BlogListScreen(),
        )),
      ),
      GoRoute(
        path: '/blog/:slug',
        pageBuilder: (_, state) => NoTransitionPage(key: state.pageKey, child: DeferredScreen(
          key: const ValueKey('def_d_pub_prod_35'),
          chunkId: 'd_pub_site',
          loader: d_pub_site.loadLibrary,
          builder: (_) =>
              d_pub_site.BlogDetailScreen(slug: state.pathParameters['slug'] ?? ''),
        )),
      ),
      GoRoute(
        path: '/announcements',
        pageBuilder: (_, state) => NoTransitionPage(
          key: state.pageKey,
          child: DeferredScreen(
            key: const ValueKey('def_d_pub_ann_list'),
            chunkId: 'd_pub_site',
            loader: d_pub_site.loadLibrary,
            builder: (_) => d_pub_site.PublicAnnouncementsScreen(
              initialCategory: state.uri.queryParameters['category'],
              initialDivision: state.uri.queryParameters['division'],
              verifyToken: state.uri.queryParameters['verify'],
              unsubscribeToken: state.uri.queryParameters['unsubscribe'],
            ),
          ),
        ),
      ),
      GoRoute(
        path: '/announcements/category/:category',
        pageBuilder: (_, state) => NoTransitionPage(
          key: state.pageKey,
          child: DeferredScreen(
            key: ValueKey('def_d_pub_ann_cat_${state.pathParameters['category'] ?? ''}'),
            chunkId: 'd_pub_site',
            loader: d_pub_site.loadLibrary,
            builder: (_) => d_pub_site.PublicAnnouncementsScreen(
              initialCategory: state.pathParameters['category'],
              initialDivision: state.uri.queryParameters['division'],
              verifyToken: state.uri.queryParameters['verify'],
              unsubscribeToken: state.uri.queryParameters['unsubscribe'],
            ),
          ),
        ),
      ),
      GoRoute(
        path: '/announcements/:slug',
        pageBuilder: (_, state) => NoTransitionPage(
          key: state.pageKey,
          child: DeferredScreen(
            key: const ValueKey('def_d_pub_ann_detail'),
            chunkId: 'd_pub_site',
            loader: d_pub_site.loadLibrary,
            builder: (_) => d_pub_site.PublicAnnouncementDetailScreen(
              slug: state.pathParameters['slug'] ?? '',
            ),
          ),
        ),
      ),
      GoRoute(
        path: '/generative-ai-adoption-in-indian-smes-where-it-pays-back-and-where-it-does-not',
        pageBuilder: (_, state) => NoTransitionPage(key: state.pageKey, child: DeferredScreen(
          key: const ValueKey('def_d_pub_prod_36'),
          chunkId: 'd_pub_site',
          loader: d_pub_site.loadLibrary,
          builder: (_) => d_pub_site.BlogDetailScreen(
              slug: 'generative-ai-adoption-in-indian-smes-where-it-pays-back-and-where-it-does-not'),
        )),
      ),
      GoRoute(
        path: '/open-source-stack-for-indian-msmes-building-a-full-digital-backbone-under-rs-10000-per-month',
        pageBuilder: (_, state) => NoTransitionPage(key: state.pageKey, child: DeferredScreen(
          key: const ValueKey('def_d_pub_prod_36b'),
          chunkId: 'd_pub_site',
          loader: d_pub_site.loadLibrary,
          builder: (_) => d_pub_site.BlogDetailScreen(
              slug: 'open-source-stack-for-indian-msmes-building-a-full-digital-backbone-under-rs-10000-per-month'),
        )),
      ),
      GoRoute(
        path: '/beyond-graphics-how-ai-is-changing-game-design-testing-and-player-retention',
        pageBuilder: (_, state) => NoTransitionPage(key: state.pageKey, child: DeferredScreen(
          key: const ValueKey('def_d_pub_prod_37'),
          chunkId: 'd_pub_site',
          loader: d_pub_site.loadLibrary,
          builder: (_) => d_pub_site.BlogDetailScreen(
              slug: 'beyond-graphics-how-ai-is-changing-game-design-testing-and-player-retention'),
        )),
      ),
      GoRoute(
        path: '/low-code-no-code-in-2026-faster-apps-without-losing-control',
        pageBuilder: (_, state) => NoTransitionPage(key: state.pageKey, child: DeferredScreen(
          key: const ValueKey('def_d_pub_prod_38'),
          chunkId: 'd_pub_site',
          loader: d_pub_site.loadLibrary,
          builder: (_) => d_pub_site.BlogDetailScreen(
              slug: 'low-code-no-code-in-2026-faster-apps-without-losing-control'),
        )),
      ),
      GoRoute(
        path: '/ai-native-development-why-ai-as-an-add-on-is-already-obsolete',
        pageBuilder: (_, state) => NoTransitionPage(key: state.pageKey, child: DeferredScreen(
          key: const ValueKey('def_d_pub_prod_39'),
          chunkId: 'd_pub_site',
          loader: d_pub_site.loadLibrary,
          builder: (_) => d_pub_site.BlogDetailScreen(
              slug: 'ai-native-development-why-ai-as-an-add-on-is-already-obsolete'),
        )),
      ),
      GoRoute(
        path: '/agentic-ai-how-autonomous-ai-agents-are-rewriting-the-software-development-lifecycle',
        pageBuilder: (_, state) => NoTransitionPage(key: state.pageKey, child: DeferredScreen(
          key: const ValueKey('def_d_pub_prod_40'),
          chunkId: 'd_pub_site',
          loader: d_pub_site.loadLibrary,
          builder: (_) => d_pub_site.BlogDetailScreen(
              slug: 'agentic-ai-how-autonomous-ai-agents-are-rewriting-the-software-development-lifecycle'),
        )),
      ),
      GoRoute(
        path: '/top-15-benefits-of-school-erp-software-in-2026',
        pageBuilder: (_, state) => NoTransitionPage(key: state.pageKey, child: DeferredScreen(
          key: const ValueKey('def_d_pub_prod_41'),
          chunkId: 'd_pub_site',
          loader: d_pub_site.loadLibrary,
          builder: (_) => d_pub_site.BlogDetailScreen(
              slug: 'top-15-benefits-of-school-erp-software-in-2026'),
        )),
      ),
      GoRoute(
        path: '/shamiit-at-lead-with-cloud-advancing-digital-transformation-together',
        pageBuilder: (_, state) => NoTransitionPage(key: state.pageKey, child: DeferredScreen(
          key: const ValueKey('def_d_pub_prod_42'),
          chunkId: 'd_pub_site',
          loader: d_pub_site.loadLibrary,
          builder: (_) => d_pub_site.BlogDetailScreen(
              slug: 'shamiit-at-lead-with-cloud-advancing-digital-transformation-together'),
        )),
      ),
      GoRoute(
        path: '/why-schools-need-erp-in-2026',
        pageBuilder: (_, state) => NoTransitionPage(key: state.pageKey, child: DeferredScreen(
          key: const ValueKey('def_d_pub_prod_43'),
          chunkId: 'd_pub_site',
          loader: d_pub_site.loadLibrary,
          builder: (_) =>
              d_pub_site.BlogDetailScreen(slug: 'why-schools-need-erp-in-2026'),
        )),
      ),
      GoRoute(
        path: '/the-ultimate-smart-erp-solution-for-schools-colleges-institutes-edushamiit',
        pageBuilder: (_, state) => NoTransitionPage(key: state.pageKey, child: DeferredScreen(
          key: const ValueKey('def_d_pub_prod_44'),
          chunkId: 'd_pub_site',
          loader: d_pub_site.loadLibrary,
          builder: (_) => d_pub_site.BlogDetailScreen(
              slug: 'the-ultimate-smart-erp-solution-for-schools-colleges-institutes-edushamiit'),
        )),
      ),
      GoRoute(
        path: '/10-leadership-qualities-that-define-vinay-prem-upadhyay-the-execution-driven-ceo-of-shamiit',
        pageBuilder: (_, state) => NoTransitionPage(key: state.pageKey, child: DeferredScreen(
          key: const ValueKey('def_d_pub_prod_45'),
          chunkId: 'd_pub_site',
          loader: d_pub_site.loadLibrary,
          builder: (_) => d_pub_site.BlogDetailScreen(
              slug: '10-leadership-qualities-that-define-vinay-prem-upadhyay-the-execution-driven-ceo-of-shamiit'),
        )),
      ),
      GoRoute(
        path: '/shamiit-leadership-team-founders-of-shami-innovation-and-technologies-llp',
        pageBuilder: (_, state) => NoTransitionPage(key: state.pageKey, child: DeferredScreen(
          key: const ValueKey('def_d_pub_prod_46'),
          chunkId: 'd_pub_site',
          loader: d_pub_site.loadLibrary,
          builder: (_) => d_pub_site.BlogDetailScreen(
              slug: 'shamiit-leadership-team-founders-of-shami-innovation-and-technologies-llp'),
        )),
      ),
      GoRoute(
        path: '/shamiit-story-how-shami-innovation-and-technologies-llp-built-a-self-funded-business-ecosystem-from-scratch',
        pageBuilder: (_, state) => NoTransitionPage(key: state.pageKey, child: DeferredScreen(
          key: const ValueKey('def_d_pub_prod_47'),
          chunkId: 'd_pub_site',
          loader: d_pub_site.loadLibrary,
          builder: (_) => d_pub_site.BlogDetailScreen(
              slug: 'shamiit-story-how-shami-innovation-and-technologies-llp-built-a-self-funded-business-ecosystem-from-scratch'),
        )),
      ),
      GoRoute(
        path: '/privacy-policy',
        pageBuilder: (_, state) => NoTransitionPage(key: state.pageKey, child: DeferredScreen(
          key: const ValueKey('def_d_pub_prod_48'),
          chunkId: 'd_pub_site',
          loader: d_pub_site.loadLibrary,
          builder: (_) => d_pub_site.PublicInfoPageScreen(pageKey: 'privacy-policy'),
        )),
      ),
      GoRoute(
        path: '/app-privacy-policy',
        pageBuilder: (_, state) => NoTransitionPage(key: state.pageKey, child: DeferredScreen(
          key: const ValueKey('def_d_pub_prod_49'),
          chunkId: 'd_pub_site',
          loader: d_pub_site.loadLibrary,
          builder: (_) => d_pub_site.PublicInfoPageScreen(pageKey: 'app-privacy-policy'),
        )),
      ),
      GoRoute(
        path: '/terms-of-service',
        pageBuilder: (_, state) => NoTransitionPage(key: state.pageKey, child: DeferredScreen(
          key: const ValueKey('def_d_pub_prod_50'),
          chunkId: 'd_pub_site',
          loader: d_pub_site.loadLibrary,
          builder: (_) => d_pub_site.PublicInfoPageScreen(pageKey: 'terms-of-service'),
        )),
      ),
      GoRoute(
        path: '/refund-policy',
        pageBuilder: (_, state) => NoTransitionPage(key: state.pageKey, child: DeferredScreen(
          key: const ValueKey('def_d_pub_prod_51'),
          chunkId: 'd_pub_site',
          loader: d_pub_site.loadLibrary,
          builder: (_) => d_pub_site.PublicInfoPageScreen(pageKey: 'refund-policy'),
        )),
      ),
      GoRoute(
        path: '/disclaimer',
        pageBuilder: (_, state) => NoTransitionPage(key: state.pageKey, child: DeferredScreen(
          key: const ValueKey('def_d_pub_prod_52'),
          chunkId: 'd_pub_site',
          loader: d_pub_site.loadLibrary,
          builder: (_) => d_pub_site.PublicInfoPageScreen(pageKey: 'disclaimer'),
        )),
      ),
      GoRoute(
        path: '/login',
        pageBuilder: (_, state) => NoTransitionPage(key: state.pageKey, child: DeferredScreen(
          key: const ValueKey('def_d_login_53'),
          chunkId: 'd_login',
          loader: d_login.loadLibrary,
          builder: (_) => d_login.CompanyLoginScreen(),
        )),
      ),
      GoRoute(
        path: '/platform/login',
        redirect: (_, state) {
          final q = state.uri.hasQuery ? '?${state.uri.query}' : '';
          return '/login$q';
        },
      ),
      GoRoute(
        path: '/meet/:meetingRef',
        pageBuilder: (context, state) => NoTransitionPage(key: state.pageKey, child: (() {
          final meetingRef = state.pathParameters['meetingRef'] ?? '';
          final token = state.uri.queryParameters['token'];
          final start = state.uri.queryParameters['start'] == '1';
          return DeferredScreen(
            key: const ValueKey('def_d_core_55'),
            chunkId: 'd_core',
            loader: d_core.loadLibrary,
            builder: (_) => d_core.MeetingRoomScreen(
              meetingRef: meetingRef,
              launchToken: token,
              startIfHost: start,
            ),
          );
        })()),
      ),
      GoRoute(
        path: '/forgot-password',
        pageBuilder: (_, state) => NoTransitionPage(key: state.pageKey, child: DeferredScreen(
          key: const ValueKey('def_d_core_56'),
          chunkId: 'd_core',
          loader: d_core.loadLibrary,
          builder: (_) => d_core.SharedForgotPasswordScreen(
            isAdmin: true,
            systemName: 'SHAMIIT Cloud',
            systemTagline: 'Master Control Plane • Company Owner Portal',
            authApiPrefix: '/auth',
            loginRoute: '/login',
            resetPasswordRoute: '/reset-password',
          ),
        )),
      ),
      GoRoute(
        path: '/otp-verification',
        pageBuilder: (_, state) => NoTransitionPage(key: state.pageKey, child: (() {
          final args = state.extra as Map<String, dynamic>?;
          final email = args?['email'] as String? ?? '';
          final isLogin = args?['isLogin'] as bool? ?? false;
          return DeferredScreen(
            key: const ValueKey('def_d_core_57'),
            chunkId: 'd_core',
            loader: d_core.loadLibrary,
            builder: (_) => Consumer(
              builder: (context, ref, _) => d_core.SharedOtpVerificationScreen(
                email: email,
                isLogin: isLogin,
                isAdmin: true,
                systemName: 'SHAMIIT Cloud',
                systemTagline: 'Master Control Plane • Company Owner Portal',
                authApiPrefix: '/auth',
                loginRoute: '/login',
                resetPasswordRoute: '/reset-password',
                onVerifyLoginOtp: (mail, otp) async {
                  final ok = await ref
                      .read(masterAuthProvider.notifier)
                      .loginWithOtp(mail, otp);
                  final mState = ref.read(masterAuthProvider);
                  if (ok) {
                    if (mState.token != null && mState.user != null) {
                      await ref
                          .read(platformAuthProvider.notifier)
                          .syncFromMasterLogin(mState.token!, mState.user!);
                    }
                    await ref.read(authProvider.notifier).initialize();
                    return d_core.OtpLoginResult(
                      success: true,
                      redirectRoute: '/platform/dashboard',
                    );
                  }
                  return d_core.OtpLoginResult(
                    success: false,
                    mfaRequired: mState.mfaRequired,
                    error: mState.error,
                  );
                },
              ),
            ),
          );
        })()),
      ),
      GoRoute(
        path: '/reset-password',
        pageBuilder: (_, state) => NoTransitionPage(key: state.pageKey, child: (() {
          final args = state.extra as Map<String, dynamic>?;
          final email = (args?['email'] as String?) ?? state.uri.queryParameters['email'] ?? '';
          final otp = (args?['otp'] as String?) ?? state.uri.queryParameters['otp'];
          return DeferredScreen(
            key: const ValueKey('def_d_core_58'),
            chunkId: 'd_core',
            loader: d_core.loadLibrary,
            builder: (_) => d_core.SharedResetPasswordScreen(
              email: email,
              otp: otp,
              isAdmin: true,
              systemName: 'SHAMIIT Cloud',
              systemTagline: 'Master Control Plane • Company Owner Portal',
              authApiPrefix: '/auth',
              loginRoute: '/login',
              resetSuccessRoute: '/password-reset-success',
              enforceStrongPassword: true,
            ),
          );
        })()),
      ),
      GoRoute(
        path: '/password-reset-success',
        pageBuilder: (_, state) => NoTransitionPage(key: state.pageKey, child: DeferredScreen(
          key: const ValueKey('def_d_core_59'),
          chunkId: 'd_core',
          loader: d_core.loadLibrary,
          builder: (_) => d_core.SharedPasswordResetSuccessScreen(
            isAdmin: true,
            loginRoute: '/login',
          ),
        )),
      ),
      GoRoute(
        path: '/platform/forgot-password',
        redirect: (_, state) {
          final q = state.uri.hasQuery ? '?${state.uri.query}' : '';
          return '/forgot-password$q';
        },
      ),
      GoRoute(
        path: '/platform/otp-verification',
        redirect: (_, state) {
          final q = state.uri.hasQuery ? '?${state.uri.query}' : '';
          return '/otp-verification$q';
        },
      ),
      GoRoute(
        path: '/platform/reset-password',
        redirect: (_, state) {
          final q = state.uri.hasQuery ? '?${state.uri.query}' : '';
          return '/reset-password$q';
        },
      ),
      GoRoute(
        path: '/platform/password-reset-success',
        redirect: (_, state) {
          final q = state.uri.hasQuery ? '?${state.uri.query}' : '';
          return '/password-reset-success$q';
        },
      ),
      GoRoute(
        path: '/activate-partner',
        pageBuilder: (_, state) => NoTransitionPage(key: state.pageKey, child: DeferredScreen(
          key: const ValueKey('def_d_activate_64'),
          chunkId: 'd_login',
          loader: d_login.loadLibrary,
          builder: (_) => d_login.PartnerActivationScreen(
            initialToken: state.uri.queryParameters['token'],
          ),
        )),
      ),
      GoRoute(
        path: '/partner/activate',
        pageBuilder: (_, state) => NoTransitionPage(key: state.pageKey, child: DeferredScreen(
          key: const ValueKey('def_d_activate_64b'),
          chunkId: 'd_login',
          loader: d_login.loadLibrary,
          builder: (_) => d_login.PartnerActivationScreen(
            initialToken: state.uri.queryParameters['token'],
          ),
        )),
      ),
      GoRoute(
        path: '/edushamiit',
        redirect: (_, __) => '/edushamiit-features',
      ),
      GoRoute(
        path: '/features',
        redirect: (_, __) => '/edushamiit-features',
      ),
      GoRoute(
        path: '/features/:slug',
        redirect: (_, state) =>
            '/edushamiit-features/${state.pathParameters['slug'] ?? ''}',
      ),
      GoRoute(
        path: '/edushamiit-features',
        pageBuilder: (_, state) => NoTransitionPage(
          key: state.pageKey,
          child: DeferredScreen(
            key: const ValueKey('def_d_partner_features_all'),
            chunkId: 'd_partner_onb',
            loader: d_partner_onb.loadLibrary,
            builder: (_) => d_partner_onb.PartnerFeaturesScreen(moduleSlug: 'all'),
          ),
        ),
      ),
      GoRoute(
        path: '/edushamiit-features/:slug',
        pageBuilder: (_, state) {
          final slug = state.pathParameters['slug'] ?? 'all';
          return NoTransitionPage(
            key: state.pageKey,
            child: DeferredScreen(
              key: ValueKey('def_d_partner_features_$slug'),
              chunkId: 'd_partner_onb',
              loader: d_partner_onb.loadLibrary,
              builder: (_) => d_partner_onb.PartnerFeaturesScreen(moduleSlug: slug),
            ),
          );
        },
      ),
      GoRoute(
        path: '/partner-program',
        pageBuilder: (_, state) => NoTransitionPage(
          key: state.pageKey,
          child: DeferredScreen(
            key: const ValueKey('def_d_partner_prog'),
            chunkId: 'd_partner_onb',
            loader: d_partner_onb.loadLibrary,
            builder: (_) => d_partner_onb.PublicPartnerProgramScreen(),
          ),
        ),
      ),
      GoRoute(
        path: '/partner/onboarding/personal-details',
        pageBuilder: (_, state) => NoTransitionPage(
          key: state.pageKey,
          child: DeferredScreen(
            key: const ValueKey('def_d_onb_step1'),
            chunkId: 'd_partner_onb',
            loader: d_partner_onb.loadLibrary,
            builder: (_) => d_partner_onb.PartnerPersonalDetailsScreen(
              preselectedPlanCode: state.uri.queryParameters['plan'],
            ),
          ),
        ),
      ),
      GoRoute(
        path: '/partner/onboarding/financial-details',
        pageBuilder: (_, state) => NoTransitionPage(
          key: state.pageKey,
          child: DeferredScreen(
            key: const ValueKey('def_d_onb_step2'),
            chunkId: 'd_partner_onb',
            loader: d_partner_onb.loadLibrary,
            builder: (_) => d_partner_onb.PartnerFinancialDetailsScreen(),
          ),
        ),
      ),
      GoRoute(
        path: '/partner/onboarding/zone-selection',
        pageBuilder: (_, state) => NoTransitionPage(
          key: state.pageKey,
          child: DeferredScreen(
            key: const ValueKey('def_d_onb_step3'),
            chunkId: 'd_partner_onb',
            loader: d_partner_onb.loadLibrary,
            builder: (_) => d_partner_onb.PartnerZoneSelectionScreen(),
          ),
        ),
      ),
      GoRoute(
        path: '/partner/onboarding/payment',
        pageBuilder: (_, state) => NoTransitionPage(
          key: state.pageKey,
          child: DeferredScreen(
            key: const ValueKey('def_d_onb_step4'),
            chunkId: 'd_partner_onb',
            loader: d_partner_onb.loadLibrary,
            builder: (_) => d_partner_onb.PartnerPaymentActivationScreen(),
          ),
        ),
      ),
      GoRoute(
        path: '/partner/onboarding/success',
        pageBuilder: (_, state) => NoTransitionPage(
          key: state.pageKey,
          child: DeferredScreen(
            key: const ValueKey('def_d_onb_success'),
            chunkId: 'd_partner_onb',
            loader: d_partner_onb.loadLibrary,
            builder: (_) => d_partner_onb.PartnerPaymentSuccessScreen(),
          ),
        ),
      ),
      GoRoute(
        path: '/partner/onboarding/loan-submitted',
        pageBuilder: (_, state) => NoTransitionPage(
          key: state.pageKey,
          child: DeferredScreen(
            key: const ValueKey('def_d_onb_loan'),
            chunkId: 'd_partner_onb',
            loader: d_partner_onb.loadLibrary,
            builder: (_) => d_partner_onb.PartnerLoanSubmittedScreen(
              loanRef: state.uri.queryParameters['ref'],
            ),
          ),
        ),
      ),
      GoRoute(
        path: '/partner/application/track',
        pageBuilder: (_, state) => NoTransitionPage(
          key: state.pageKey,
          child: DeferredScreen(
            key: const ValueKey('def_d_onb_track'),
            chunkId: 'd_partner_onb',
            loader: d_partner_onb.loadLibrary,
            builder: (_) => d_partner_onb.PartnerApplicationTrackerScreen(
              initialRef: state.uri.queryParameters['ref'],
            ),
          ),
        ),
      ),
      ShellRoute(
        navigatorKey: platformShellKey,
        builder: (_, __, child) => DeferredScreen(
          key: const ValueKey('def_d_shell_65'),
          chunkId: 'd_plat',
          loader: d_plat.loadLibrary,
          builder: (_) => d_plat.PlatformShellScreen(child: child),
        ),
        routes: [
          GoRoute(path: '/platform', redirect: (_, __) => '/platform/dashboard'),
          GoRoute(
            path: '/platform/dashboard',
            pageBuilder: (_, __) => NoTransitionPage(
              key: const ValueKey('plat_dashboard'),
              child: DeferredScreen(
                key: const ValueKey('def_d_dash_66'),
                chunkId: 'd_plat',
                loader: d_plat.loadLibrary,
                builder: (_) => d_plat.PlatformDashboardScreen(),
              ),
            ),
          ),
          GoRoute(
            path: '/platform/institutes',
            pageBuilder: (_, __) => NoTransitionPage(
              key: const ValueKey('plat_institutes'),
              child: DeferredScreen(
                key: const ValueKey('def_d_insts_67'),
                chunkId: 'd_plat',
                loader: d_plat.loadLibrary,
                builder: (_) => d_plat.PlatformInstitutesScreen(),
              ),
            ),
          ),
          GoRoute(
            path: '/platform/partners/hub',
            pageBuilder: (_, state) {
              final tab = int.tryParse(state.uri.queryParameters['tab'] ?? '') ??
                  getLastSyncedTab('/platform/partners/hub') ??
                  0;
              return NoTransitionPage(
                key: const ValueKey('plat_partner_hub'),
                child: DeferredScreen(
                  key: const ValueKey('def_d_partner_hub'),
                  chunkId: 'd_plat',
                  loader: d_plat.loadLibrary,
                  builder: (_) => d_plat.PlatformPartnerManagementScreen(
                    initialTab: tab,
                    initialAppId: state.uri.queryParameters['app_id'],
                    initialKycId: state.uri.queryParameters['kyc_id'],
                    initialLoanId: state.uri.queryParameters['loan_id'],
                  ),
                ),
              );
            },
          ),
          GoRoute(
            path: '/platform/institutes/register',
            pageBuilder: (_, __) => NoTransitionPage(
              child: DeferredScreen(
                key: const ValueKey('def_d_inst_reg_68'),
                chunkId: 'd_plat',
                loader: d_plat.loadLibrary,
                builder: (_) => d_plat.PlatformInstituteRegisterScreen(),
              ),
            ),
          ),
          GoRoute(
            path: '/platform/institutes/:instituteId',
            pageBuilder: (_, state) {
              final iid = state.pathParameters['instituteId']!;
              final tab = int.tryParse(state.uri.queryParameters['tab'] ?? '') ??
                  getLastSyncedTab('/platform/institutes/$iid') ??
                  0;
              return NoTransitionPage(
                key: ValueKey('plat_sch_$iid'),
                child: DeferredScreen(
                  key: const ValueKey('def_d_inst_det_69'),
                  chunkId: 'd_plat',
                  loader: d_plat.loadLibrary,
                  builder: (_) => d_plat.PlatformInstituteDetailScreen(
                    instituteId: iid,
                    initialTab: tab,
                  ),
                ),
              );
            },
          ),
          GoRoute(
            path: '/platform/institutes/:instituteId/users',
            pageBuilder: (_, state) => NoTransitionPage(
              key: ValueKey('plat_sch_usr_${state.pathParameters['instituteId']}'),
              child: DeferredScreen(
                key: const ValueKey('def_d_inst_det_70'),
                chunkId: 'd_plat',
                loader: d_plat.loadLibrary,
                builder: (_) => d_plat.PlatformInstituteDetailScreen(
                  instituteId: state.pathParameters['instituteId']!,
                  initialTab: 2,
                ),
              ),
            ),
          ),
          GoRoute(
            path: '/platform/users',
            pageBuilder: (_, __) => NoTransitionPage(
              key: const ValueKey('plat_users'),
              child: DeferredScreen(
                key: const ValueKey('def_d_core_71'),
                chunkId: 'd_core',
                loader: d_core.loadLibrary,
                builder: (_) => d_core.AdminUsersScreen(),
              ),
            ),
          ),
          GoRoute(
            path: '/platform/roles',
            pageBuilder: (_, state) {
              final tab = int.tryParse(state.uri.queryParameters['tab'] ?? '') ??
                  getLastSyncedTab('/platform/roles') ??
                  0;
              return NoTransitionPage(
                key: const ValueKey('plat_roles'),
                child: DeferredScreen(
                  key: const ValueKey('def_d_core_72'),
                  chunkId: 'd_core',
                  loader: d_core.loadLibrary,
                  builder: (_) => d_core.AdminRolesScreen(initialTab: tab),
                ),
              );
            },
          ),
          GoRoute(
            path: '/platform/subscriptions',
            pageBuilder: (_, state) => NoTransitionPage(
              key: ValueKey('plat_sub_${state.uri.queryParameters['institute_id'] ?? ''}'),
              child: DeferredScreen(
                key: const ValueKey('def_d_subs_73'),
                chunkId: 'd_plat',
                loader: d_plat.loadLibrary,
                builder: (_) => d_plat.PlatformSubscriptionsScreen(
                  initialTab: 1,
                  initialInstituteId: state.uri.queryParameters['institute_id'],
                  initialPlanCode: state.uri.queryParameters['plan'],
                ),
              ),
            ),
          ),
          GoRoute(
            path: '/platform/subscriptions/plans',
            pageBuilder: (_, state) => NoTransitionPage(
              key: ValueKey('plat_plans_${state.uri.queryParameters['institute_id'] ?? ''}'),
              child: DeferredScreen(
                key: const ValueKey('def_d_subs_74'),
                chunkId: 'd_plat',
                loader: d_plat.loadLibrary,
                builder: (_) => d_plat.PlatformSubscriptionsScreen(
                  initialTab: 0,
                  initialInstituteId: state.uri.queryParameters['institute_id'],
                  initialPlansView: state.uri.queryParameters['view'],
                ),
              ),
            ),
          ),
          GoRoute(
            path: '/platform/billing',
            pageBuilder: (_, state) {
              final subtab = int.tryParse(state.uri.queryParameters['subtab'] ?? '');
              final invId = state.uri.queryParameters['invoice_id'] ?? state.uri.queryParameters['id'];
              return NoTransitionPage(
                key: ValueKey('plat_bill_${state.uri.queryParameters['institute_id'] ?? ''}_${invId ?? ''}'),
                child: DeferredScreen(
                  key: const ValueKey('def_d_subs_75'),
                  chunkId: 'd_plat',
                  loader: d_plat.loadLibrary,
                  builder: (_) => d_plat.PlatformSubscriptionsScreen(
                    initialTab: 2,
                    initialInstituteId: state.uri.queryParameters['institute_id'],
                    initialBillingSubView: subtab,
                    initialInvoiceId: invId,
                  ),
                ),
              );
            },
          ),
          GoRoute(
            path: '/platform/analytics',
            pageBuilder: (_, state) {
              final tab = int.tryParse(state.uri.queryParameters['tab'] ?? '') ??
                  getLastSyncedTab('/platform/analytics') ??
                  0;
              return NoTransitionPage(
                key: const ValueKey('plat_analytics'),
                child: DeferredScreen(
                  key: const ValueKey('def_d_analytics_76'),
                  chunkId: 'd_plat',
                  loader: d_plat.loadLibrary,
                  builder: (_) => d_plat.PlatformAnalyticsScreen(initialTab: tab),
                ),
              );
            },
          ),
          GoRoute(path: '/platform/analytics/revenue', redirect: (_, __) => '/platform/analytics?tab=0'),
          GoRoute(path: '/platform/analytics/usage', redirect: (_, __) => '/platform/analytics?tab=1'),
          GoRoute(
            path: '/platform/support-sessions',
            pageBuilder: (_, state) => NoTransitionPage(
              key: ValueKey('plat_ss_${state.uri.queryParameters['institute_id'] ?? ''}'),
              child: DeferredScreen(
                key: const ValueKey('def_d_supp_77'),
                chunkId: 'd_plat',
                loader: d_plat.loadLibrary,
                builder: (_) => d_plat.PlatformSupportSessionsScreen(
                  preselectedInstituteId: state.uri.queryParameters['institute_id'],
                ),
              ),
            ),
          ),
          GoRoute(
            path: '/platform/support-sessions/:id',
            pageBuilder: (_, state) => NoTransitionPage(
              key: ValueKey('plat_ss_det_${state.pathParameters['id']}'),
              child: DeferredScreen(
                key: const ValueKey('def_d_supp_78'),
                chunkId: 'd_plat',
                loader: d_plat.loadLibrary,
                builder: (_) => d_plat.PlatformSupportSessionsScreen(
                    detailSessionId: state.pathParameters['id']!),
              ),
            ),
          ),
          GoRoute(
            path: '/platform/audit-logs',
            pageBuilder: (_, __) => NoTransitionPage(
              child: DeferredScreen(
                key: const ValueKey('def_d_core_79'),
                chunkId: 'd_core',
                loader: d_core.loadLibrary,
                builder: (_) => d_core.AuditLogScreen(),
              ),
            ),
          ),
          GoRoute(
            path: '/platform/config',
            pageBuilder: (_, state) {
              final tab = int.tryParse(state.uri.queryParameters['tab'] ?? '') ??
                  getLastSyncedTab('/platform/config') ??
                  0;
              return NoTransitionPage(
                key: const ValueKey('plat_config'),
                child: DeferredScreen(
                  key: const ValueKey('def_d_config_80'),
                  chunkId: 'd_plat',
                  loader: d_plat.loadLibrary,
                  builder: (_) => d_plat.PlatformConfigScreen(initialTab: tab),
                ),
              );
            },
          ),
          GoRoute(
            path: '/platform/website',
            pageBuilder: (_, state) {
              final tab = int.tryParse(state.uri.queryParameters['tab'] ?? '') ??
                  getLastSyncedTab('/platform/website') ??
                  0;
              return NoTransitionPage(
                key: const ValueKey('plat_website_studio'),
                child: DeferredScreen(
                  key: const ValueKey('def_d_cms_81'),
                  chunkId: 'd_plat',
                  loader: d_plat.loadLibrary,
                  builder: (_) => d_plat.PlatformWebsiteStudioScreen(initialTab: tab),
                ),
              );
            },
          ),
          GoRoute(
            path: '/platform/system-config',
            pageBuilder: (_, state) {
              final tab = int.tryParse(state.uri.queryParameters['tab'] ?? '') ??
                  getLastSyncedTab('/platform/system-config') ??
                  0;
              return NoTransitionPage(
                key: const ValueKey('plat_system_config'),
                child: DeferredScreen(
                  key: const ValueKey('def_d_syscfg_82'),
                  chunkId: 'd_plat',
                  loader: d_plat.loadLibrary,
                  builder: (_) => d_plat.AdminSystemConfigScreen(initialTab: tab),
                ),
              );
            },
          ),
          GoRoute(
            path: '/platform/domains',
            pageBuilder: (_, state) => NoTransitionPage(
              key: ValueKey('plat_dom_${state.uri.queryParameters['institute_id'] ?? 'all'}'),
              child: DeferredScreen(
                key: const ValueKey('def_d_domains_83'),
                chunkId: 'd_plat',
                loader: d_plat.loadLibrary,
                builder: (_) => d_plat.PlatformDomainsScreen(
                    preselectedInstituteId: state.uri.queryParameters['institute_id']),
              ),
            ),
          ),
          GoRoute(
            path: '/platform/data-management',
            pageBuilder: (_, __) => NoTransitionPage(
              child: DeferredScreen(
                key: const ValueKey('def_d_backups_84'),
                chunkId: 'd_plat',
                loader: d_plat.loadLibrary,
                builder: (_) => d_plat.PlatformDataBackupsScreen(initialTab: 0),
              ),
            ),
          ),
          GoRoute(
            path: '/platform/backups',
            pageBuilder: (_, __) => NoTransitionPage(
              child: DeferredScreen(
                key: const ValueKey('def_d_backups_85'),
                chunkId: 'd_plat',
                loader: d_plat.loadLibrary,
                builder: (_) => d_plat.PlatformDataBackupsScreen(initialTab: 1),
              ),
            ),
          ),
          GoRoute(
            path: '/platform/data-management/deletions',
            pageBuilder: (_, state) {
              final reqId = state.uri.queryParameters['request_id'];
              return NoTransitionPage(
                key: ValueKey('plat_del_${reqId ?? 'all'}'),
                child: DeferredScreen(
                  key: ValueKey('def_d_backups_86_${reqId ?? 'all'}'),
                  chunkId: 'd_plat',
                  loader: d_plat.loadLibrary,
                  builder: (_) => d_plat.PlatformDataBackupsScreen(
                    initialTab: 2,
                    initialRequestId: reqId,
                  ),
                ),
              );
            },
          ),
          GoRoute(
            path: '/platform/data-management/integrity',
            pageBuilder: (_, __) => NoTransitionPage(
              child: DeferredScreen(
                key: const ValueKey('def_d_backups_87'),
                chunkId: 'd_plat',
                loader: d_plat.loadLibrary,
                builder: (_) => d_plat.PlatformDataBackupsScreen(initialTab: 3),
              ),
            ),
          ),
          GoRoute(
            path: '/platform/tickets',
            pageBuilder: (_, state) {
              final ticketId = state.uri.queryParameters['ticket_id'];
              return NoTransitionPage(
                key: ValueKey('plat_tkt_${ticketId ?? 'all'}'),
                child: DeferredScreen(
                  key: const ValueKey('def_d_tkt_88'),
                  chunkId: 'd_plat',
                  loader: d_plat.loadLibrary,
                  builder: (_) => d_plat.PlatformTicketsScreen(initialTicketId: ticketId),
                ),
              );
            },
          ),
          GoRoute(path: '/platform/support', redirect: (_, __) => '/platform/tickets'),
          GoRoute(
            path: '/platform/contact-queries',
            pageBuilder: (_, state) {
              final tab = int.tryParse(state.uri.queryParameters['tab'] ?? '') ??
                  getLastSyncedTab('/platform/contact-queries') ??
                  0;
              final queryId = state.uri.queryParameters['query_id'];
              return NoTransitionPage(
                key: ValueKey('plat_cq_${queryId ?? 'all'}'),
                child: DeferredScreen(
                  key: const ValueKey('def_d_cqueries_89'),
                  chunkId: 'd_plat',
                  loader: d_plat.loadLibrary,
                  builder: (_) => d_plat.ContactQueriesScreen(initialTab: tab, initialQueryId: queryId),
                ),
              );
            },
          ),
          GoRoute(
            path: '/platform/live-chat',
            pageBuilder: (_, state) {
              final tab = int.tryParse(state.uri.queryParameters['tab'] ?? '') ??
                  getLastSyncedTab('/platform/live-chat') ??
                  0;
              return NoTransitionPage(
                key: const ValueKey('plat_live_chat'),
                child: DeferredScreen(
                  key: const ValueKey('def_d_lchat_90'),
                  chunkId: 'd_plat',
                  loader: d_plat.loadLibrary,
                  builder: (_) => d_plat.LiveChatSupportScreen(
                    initialTab: tab,
                    initialConversationId:
                        state.uri.queryParameters['conv_id'] ??
                            state.uri.queryParameters['conv'],
                  ),
                ),
              );
            },
          ),
          GoRoute(
            path: '/platform/hr/overview',
            pageBuilder: (_, __) => NoTransitionPage(
              child: DeferredScreen(
                key: const ValueKey('def_d_hrov_91'),
                chunkId: 'd_plat',
                loader: d_plat.loadLibrary,
                builder: (_) => d_plat.HROverviewScreen(),
              ),
            ),
          ),
          GoRoute(
            path: '/platform/hr/recruitment',
            pageBuilder: (_, __) => NoTransitionPage(
              child: DeferredScreen(
                key: const ValueKey('def_d_recr_92'),
                chunkId: 'd_plat',
                loader: d_plat.loadLibrary,
                builder: (_) => d_plat.RecruitmentScreen(),
              ),
            ),
          ),
          GoRoute(
            path: '/platform/hr/onboarding',
            pageBuilder: (_, __) => NoTransitionPage(
              child: DeferredScreen(
                key: const ValueKey('def_d_onb_93'),
                chunkId: 'd_plat',
                loader: d_plat.loadLibrary,
                builder: (_) => d_plat.HROnboardingScreen(),
              ),
            ),
          ),
          GoRoute(
            path: '/platform/hr/training',
            pageBuilder: (_, __) => NoTransitionPage(
              child: DeferredScreen(
                key: const ValueKey('def_d_trn_94'),
                chunkId: 'd_plat',
                loader: d_plat.loadLibrary,
                builder: (_) => d_plat.HRTrainingScreen(),
              ),
            ),
          ),
          GoRoute(
            path: '/platform/hr/policies',
            pageBuilder: (_, state) {
              final policyId = state.uri.queryParameters['policy_id'];
              return NoTransitionPage(
                key: ValueKey('plat_pol_${policyId ?? 'all'}'),
                child: DeferredScreen(
                  key: const ValueKey('def_d_pol_95'),
                  chunkId: 'd_plat',
                  loader: d_plat.loadLibrary,
                  builder: (_) => d_plat.HRPoliciesScreen(initialPolicyId: policyId),
                ),
              );
            },
          ),
          GoRoute(
            path: '/platform/hr/attendance',
            pageBuilder: (_, state) {
              final tab = int.tryParse(state.uri.queryParameters['tab'] ?? '') ??
                  getLastSyncedTab('/platform/hr/attendance') ??
                  1;
              final leaveId = state.uri.queryParameters['leave_id'];
              return NoTransitionPage(
                key: ValueKey('plat_att_${leaveId ?? 'all'}'),
                child: DeferredScreen(
                  key: const ValueKey('def_d_core_96'),
                  chunkId: 'd_core',
                  loader: d_core.loadLibrary,
                  builder: (_) => d_core.AttendanceManagementScreen(
                    initialTab: tab,
                    initialLeaveId: leaveId,
                  ),
                ),
              );
            },
          ),
          GoRoute(
            path: '/platform/hr/payroll',
            pageBuilder: (_, __) => NoTransitionPage(
              key: const ValueKey('plat_payroll'),
              child: DeferredScreen(
                key: const ValueKey('def_d_core_97'),
                chunkId: 'd_core',
                loader: d_core.loadLibrary,
                builder: (_) => d_core.StaffSalaryManagementScreen(),
              ),
            ),
          ),
          GoRoute(path: '/platform/salary', redirect: (_, __) => '/platform/hr/payroll'),
          GoRoute(
            path: '/platform/finance',
            pageBuilder: (_, state) {
              final voucherId = state.uri.queryParameters['id'];
              final tab = int.tryParse(state.uri.queryParameters['tab'] ?? '') ??
                  (voucherId != null ? 4 : null) ??
                  getLastSyncedTab('/platform/finance') ??
                  0;
              final activeOrgId =
                  state.uri.queryParameters['institute_id'] ??
                  ref.read(masterAuthProvider).user?['institute_id']?.toString() ??
                  ref.read(platformAuthProvider).user?['institute_id']?.toString() ??
                  '00000000-0000-0000-0000-000000000001';
              return NoTransitionPage(
                key: ValueKey('plat_fin_${voucherId ?? 'all'}'),
                child: DeferredScreen(
                  key: ValueKey('def_d_fin_98_${voucherId ?? 'all'}'),
                  chunkId: 'd_plat',
                  loader: d_plat.loadLibrary,
                  builder: (_) => d_plat.FinanceSuiteScreen(
                    initialTab: tab,
                    instituteId: activeOrgId,
                    initialVoucherId: voucherId,
                  ),
                ),
              );
            },
          ),
          GoRoute(
            path: '/platform/offices',
            pageBuilder: (_, state) {
              final bookingId = state.uri.queryParameters['booking_id'];
              final tab = int.tryParse(state.uri.queryParameters['tab'] ?? '') ??
                  (bookingId != null ? 2 : null) ??
                  getLastSyncedTab('/platform/offices') ??
                  0;
              return NoTransitionPage(
                key: ValueKey('plat_off_${bookingId ?? 'all'}'),
                child: DeferredScreen(
                  key: ValueKey('def_d_core_99_${bookingId ?? 'all'}'),
                  chunkId: 'd_core',
                  loader: d_core.loadLibrary,
                  builder: (_) => d_core.CampusManagementScreen(
                    initialTab: tab,
                    initialBookingId: bookingId,
                  ),
                ),
              );
            },
          ),
          GoRoute(
            path: '/platform/space-booking',
            pageBuilder: (_, state) {
              final bookingId = state.uri.queryParameters['booking_id'];
              return NoTransitionPage(
                key: ValueKey('plat_space_booking_${bookingId ?? 'all'}'),
                child: DeferredScreen(
                  key: ValueKey('def_d_core_99_sb_${bookingId ?? 'all'}'),
                  chunkId: 'd_core',
                  loader: d_core.loadLibrary,
                  builder: (_) => d_core.CampusManagementScreen(
                    initialTab: 2,
                    initialBookingId: bookingId,
                  ),
                ),
              );
            },
          ),
          GoRoute(path: '/platform/campus', redirect: (_, __) => '/platform/offices'),
          GoRoute(
            path: '/platform/meetings',
            pageBuilder: (_, state) {
              final tab = int.tryParse(state.uri.queryParameters['tab'] ?? '') ??
                  getLastSyncedTab('/platform/meetings') ??
                  0;
              return NoTransitionPage(
                key: const ValueKey('plat_meet'),
                child: DeferredScreen(
                  key: const ValueKey('def_d_core_100'),
                  chunkId: 'd_core',
                  loader: d_core.loadLibrary,
                  builder: (_) => d_core.LiveClassManagementScreen(initialTabIndex: tab),
                ),
              );
            },
          ),
          GoRoute(path: '/platform/live-classes', redirect: (_, __) => '/platform/meetings'),
          GoRoute(
            path: '/platform/lms',
            pageBuilder: (_, __) => NoTransitionPage(
              child: DeferredScreen(
                key: const ValueKey('def_d_core_101'),
                chunkId: 'd_core',
                loader: d_core.loadLibrary,
                builder: (_) => d_core.LmsHomeScreen(
                  courseRoutePrefix: '/platform/lms/course',
                  studioRoute: '/platform/lms/studio',
                  xpRoute: '/platform/leaderboard',
                  isStaffOverride: true,
                ),
              ),
            ),
          ),
          GoRoute(
            path: '/platform/lms/studio',
            pageBuilder: (_, state) {
              final tab = int.tryParse(state.uri.queryParameters['tab'] ?? '') ??
                  getLastSyncedTab('/platform/lms/studio') ??
                  0;
              return NoTransitionPage(
                key: const ValueKey('plat_lms_studio'),
                child: DeferredScreen(
                  key: const ValueKey('def_d_core_102'),
                  chunkId: 'd_core',
                  loader: d_core.loadLibrary,
                  builder: (_) => d_core.LmsTeacherStudioScreen(
                    courseRoutePrefix: '/platform/lms/course',
                    discoverRoute: '/platform/lms',
                    initialMainTab: tab,
                  ),
                ),
              );
            },
          ),
          GoRoute(
            path: '/platform/lms/course/:courseId',
            pageBuilder: (_, state) => NoTransitionPage(
              key: ValueKey('plat_lms_c_${state.pathParameters['courseId']}'),
              child: DeferredScreen(
                key: const ValueKey('def_d_core_103'),
                chunkId: 'd_core',
                loader: d_core.loadLibrary,
                builder: (_) => d_core.LmsCourseDetailScreen(
                  courseId: state.pathParameters['courseId'] ?? '',
                  initialTopicId: state.uri.queryParameters['topic_id'],
                ),
              ),
            ),
          ),
          GoRoute(
            path: '/platform/modules',
            pageBuilder: (_, state) {
              final reqId = state.uri.queryParameters['request_id'];
              final tab = int.tryParse(state.uri.queryParameters['tab'] ?? '') ??
                  (reqId != null ? 3 : null) ??
                  getLastSyncedTab('/platform/modules') ??
                  0;
              return NoTransitionPage(
                key: ValueKey('plat_mod_${reqId ?? 'all'}'),
                child: DeferredScreen(
                  key: ValueKey('def_d_core_104_${reqId ?? 'all'}'),
                  chunkId: 'd_core',
                  loader: d_core.loadLibrary,
                  builder: (_) => d_core.ModuleToggleScreen(
                    initialTab: tab,
                    initialRequestId: reqId,
                  ),
                ),
              );
            },
          ),
          GoRoute(path: '/platform/compliance', redirect: (_, __) => '/platform/compliance/documents'),
          GoRoute(
            path: '/platform/compliance/documents',
            pageBuilder: (_, __) => NoTransitionPage(
              child: DeferredScreen(
                key: const ValueKey('def_d_compliance_105'),
                chunkId: 'd_plat',
                loader: d_plat.loadLibrary,
                builder: (_) => d_plat.PlatformComplianceScreen(initialTab: 0),
              ),
            ),
          ),
          GoRoute(
            path: '/platform/compliance/agreements',
            pageBuilder: (_, state) => NoTransitionPage(
              child: DeferredScreen(
                key: const ValueKey('def_d_compliance_106'),
                chunkId: 'd_plat',
                loader: d_plat.loadLibrary,
                builder: (_) => d_plat.PlatformComplianceScreen(
                  initialTab: 1,
                  initialSubTab: int.tryParse(state.uri.queryParameters['subtab'] ?? ''),
                ),
              ),
            ),
          ),
          GoRoute(
            path: '/platform/compliance/data-requests',
            pageBuilder: (_, state) => NoTransitionPage(
              child: DeferredScreen(
                key: const ValueKey('def_d_compliance_107'),
                chunkId: 'd_plat',
                loader: d_plat.loadLibrary,
                builder: (_) => d_plat.PlatformComplianceScreen(
                  initialTab: 2,
                  initialSubTab: int.tryParse(state.uri.queryParameters['subtab'] ?? ''),
                ),
              ),
            ),
          ),
          GoRoute(
            path: '/platform/compliance/retention',
            pageBuilder: (_, state) => NoTransitionPage(
              child: DeferredScreen(
                key: const ValueKey('def_d_compliance_108'),
                chunkId: 'd_plat',
                loader: d_plat.loadLibrary,
                builder: (_) => d_plat.PlatformComplianceScreen(
                  initialTab: 3,
                  initialSubTab: int.tryParse(state.uri.queryParameters['subtab'] ?? ''),
                ),
              ),
            ),
          ),
          GoRoute(
            path: '/platform/compliance/governance',
            pageBuilder: (_, state) => NoTransitionPage(
              child: DeferredScreen(
                key: const ValueKey('def_d_compliance_109'),
                chunkId: 'd_plat',
                loader: d_plat.loadLibrary,
                builder: (_) => d_plat.PlatformComplianceScreen(
                  initialTab: 4,
                  initialSubTab: int.tryParse(state.uri.queryParameters['subtab'] ?? ''),
                ),
              ),
            ),
          ),
          GoRoute(
            path: '/platform/notifications',
            pageBuilder: (_, __) => NoTransitionPage(
              child: DeferredScreen(
                key: const ValueKey('def_d_core_110'),
                chunkId: 'd_core',
                loader: d_core.loadLibrary,
                builder: (_) => d_core.AlertsNotificationsScreen(isPlatformPortal: true),
              ),
            ),
          ),
          GoRoute(
            path: '/platform/approvals',
            pageBuilder: (_, __) => NoTransitionPage(
              child: DeferredScreen(
                key: const ValueKey('def_d_approvals_110a'),
                chunkId: 'd_plat',
                loader: d_plat.loadLibrary,
                builder: (_) => d_plat.PlatformApprovalsScreen(),
              ),
            ),
          ),
          GoRoute(
            path: '/platform/infra',
            pageBuilder: (_, state) {
              final tab = int.tryParse(state.uri.queryParameters['tab'] ?? '') ??
                  getLastSyncedTab('/platform/infra') ??
                  0;
              return NoTransitionPage(
                key: const ValueKey('plat_infra'),
                child: DeferredScreen(
                  key: const ValueKey('def_d_core_111'),
                  chunkId: 'd_core',
                  loader: d_core.loadLibrary,
                  builder: (_) => d_core.AdminInfraMonitorScreen(initialTab: tab),
                ),
              );
            },
          ),
          GoRoute(
            path: '/platform/apis',
            pageBuilder: (_, __) => NoTransitionPage(
              child: DeferredScreen(
                key: const ValueKey('def_d_core_112'),
                chunkId: 'd_core',
                loader: d_core.loadLibrary,
                builder: (_) => d_core.ApisScreen(),
              ),
            ),
          ),
          GoRoute(
            path: '/platform/lookups',
            pageBuilder: (_, __) => NoTransitionPage(
              child: DeferredScreen(
                key: const ValueKey('def_d_core_113'),
                chunkId: 'd_core',
                loader: d_core.loadLibrary,
                builder: (_) => d_core.LookupManagementScreen(),
              ),
            ),
          ),
          GoRoute(
            path: '/platform/work',
            pageBuilder: (_, state) {
              final tab = int.tryParse(state.uri.queryParameters['tab'] ?? '') ??
                  getLastSyncedTab('/platform/work') ??
                  0;
              return NoTransitionPage(
                key: const ValueKey('plat_work'),
                child: DeferredScreen(
                  key: const ValueKey('def_d_core_114'),
                  chunkId: 'd_core',
                  loader: d_core.loadLibrary,
                  builder: (_) => d_core.WorkManagementScreen(
                    initialTabIndex: tab,
                    initialItemId: state.uri.queryParameters['item_id'],
                  ),
                ),
              );
            },
          ),
          GoRoute(
            path: '/platform/work/board',
            pageBuilder: (_, state) {
              final itemId = state.uri.queryParameters['item_id'];
              return NoTransitionPage(
                key: ValueKey('plat_work_board_${itemId ?? 'all'}'),
                child: DeferredScreen(
                  key: ValueKey('def_d_core_115_${itemId ?? 'all'}'),
                  chunkId: 'd_core',
                  loader: d_core.loadLibrary,
                  builder: (_) => d_core.WorkManagementScreen(
                    initialTabIndex: 0,
                    initialItemId: itemId,
                  ),
                ),
              );
            },
          ),
          GoRoute(
            path: '/platform/work/list',
            pageBuilder: (_, state) {
              final itemId = state.uri.queryParameters['item_id'];
              return NoTransitionPage(
                child: DeferredScreen(
                  key: const ValueKey('def_d_core_116'),
                  chunkId: 'd_core',
                  loader: d_core.loadLibrary,
                  builder: (_) => d_core.WorkManagementScreen(
                    initialTabIndex: 1,
                    initialItemId: itemId,
                  ),
                ),
              );
            },
          ),
          GoRoute(
            path: '/platform/work/backlog',
            pageBuilder: (_, state) {
              final itemId = state.uri.queryParameters['item_id'];
              return NoTransitionPage(
                child: DeferredScreen(
                  key: const ValueKey('def_d_core_117'),
                  chunkId: 'd_core',
                  loader: d_core.loadLibrary,
                  builder: (_) => d_core.WorkManagementScreen(
                    initialTabIndex: 2,
                    initialItemId: itemId,
                  ),
                ),
              );
            },
          ),
          GoRoute(
            path: '/platform/work/sprints',
            pageBuilder: (_, __) => NoTransitionPage(
              child: DeferredScreen(
                key: const ValueKey('def_d_core_118'),
                chunkId: 'd_core',
                loader: d_core.loadLibrary,
                builder: (_) => d_core.WorkManagementScreen(initialTabIndex: 3),
              ),
            ),
          ),
          GoRoute(
            path: '/platform/work/team',
            pageBuilder: (_, __) => NoTransitionPage(
              child: DeferredScreen(
                key: const ValueKey('def_d_core_119'),
                chunkId: 'd_core',
                loader: d_core.loadLibrary,
                builder: (_) => d_core.WorkManagementScreen(initialTabIndex: 4),
              ),
            ),
          ),
          GoRoute(
            path: '/platform/leaderboard',
            pageBuilder: (_, state) {
              final tabParam = state.uri.queryParameters['tab'];
              final pUser = ref.read(platformAuthProvider).user ?? ref.read(masterAuthProvider).user;
              return NoTransitionPage(
                key: ValueKey('plat_xp_${tabParam ?? 'default'}'),
                child: DeferredScreen(
                  key: ValueKey('def_d_xp_${tabParam ?? 'default'}'),
                  chunkId: 'd_core',
                  loader: d_core.loadLibrary,
                  builder: (_) => d_core.LeaderboardXpScreen(
                    initialTabIndex: tabParam != null
                        ? d_core.parseXpTabIndex(tabParam)
                        : (getLastSyncedTab('/platform/leaderboard') ?? 0),
                    routeBasePath: '/platform/leaderboard',
                    currentUserId: pUser?['id']?.toString(),
                    currentUserRole: pUser?['role']?.toString() ?? 'company_owner',
                  ),
                ),
              );
            },
          ),
          GoRoute(
            path: '/platform/documents',
            pageBuilder: (_, state) {
              final docId = state.uri.queryParameters['doc_id'] ?? state.uri.queryParameters['id'];
              return NoTransitionPage(
                key: ValueKey('plat_docs_${docId ?? 'all'}'),
                child: DeferredScreen(
                  key: const ValueKey('def_d_core_120'),
                  chunkId: 'd_core',
                  loader: d_core.loadLibrary,
                  builder: (_) => d_core.DocumentsScreen(initialDocId: docId),
                ),
              );
            },
          ),
          GoRoute(
            path: '/platform/vault',
            pageBuilder: (_, __) => NoTransitionPage(
              child: DeferredScreen(
                key: const ValueKey('def_d_core_121'),
                chunkId: 'd_core',
                loader: d_core.loadLibrary,
                builder: (_) => d_core.VaultSecretsScreen(),
              ),
            ),
          ),
          GoRoute(
            path: '/platform/identity',
            pageBuilder: (context, state) {
              final tab = int.tryParse(state.uri.queryParameters['tab'] ?? '') ??
                  getLastSyncedTab('/platform/identity') ??
                  0;
              return NoTransitionPage(
                key: const ValueKey('plat_identity'),
                child: DeferredScreen(
                  key: const ValueKey('def_d_ident_122'),
                  chunkId: 'd_plat',
                  loader: d_plat.loadLibrary,
                  builder: (_) => d_plat.PlatformIdentityHubScreen(
                    initialTab: tab,
                    initialOrgId: state.uri.queryParameters['org_id'],
                  ),
                ),
              );
            },
          ),
          GoRoute(
            path: '/platform/payment-bridge',
            pageBuilder: (context, state) {
              final tab = int.tryParse(state.uri.queryParameters['tab'] ?? '') ??
                  getLastSyncedTab('/platform/payment-bridge') ??
                  0;
              return NoTransitionPage(
                key: const ValueKey('plat_pay_bridge'),
                child: DeferredScreen(
                  key: const ValueKey('def_d_pay_123'),
                  chunkId: 'd_plat',
                  loader: d_plat.loadLibrary,
                  builder: (_) => d_plat.PlatformPaymentBridgeScreen(
                    preselectedOrgId: state.uri.queryParameters['org_id'],
                    initialTab: tab,
                  ),
                ),
              );
            },
          ),
          GoRoute(
            path: '/platform/sms-gateway',
            pageBuilder: (context, state) {
              final tab = int.tryParse(state.uri.queryParameters['tab'] ?? '') ??
                  getLastSyncedTab('/platform/sms-gateway') ??
                  0;
              return NoTransitionPage(
                key: const ValueKey('plat_sms_gateway'),
                child: DeferredScreen(
                  key: const ValueKey('def_d_sms_124'),
                  chunkId: 'd_plat',
                  loader: d_plat.loadLibrary,
                  builder: (_) => d_plat.PlatformSmsGatewayScreen(
                    preselectedOrgId: state.uri.queryParameters['org_id'],
                    initialTab: tab,
                  ),
                ),
              );
            },
          ),
          GoRoute(
            path: '/platform/calendar',
            pageBuilder: (_, state) {
              final eventId = state.uri.queryParameters['event_id'] ??
                  state.uri.queryParameters['schedule_id'];
              return NoTransitionPage(
                key: ValueKey('plat_calendar_${eventId ?? 'all'}'),
                child: DeferredScreen(
                  key: ValueKey('def_d_core_125_${eventId ?? 'all'}'),
                  chunkId: 'd_core',
                  loader: d_core.loadLibrary,
                  builder: (_) => d_core.UniversalCalendarScreen(),
                ),
              );
            },
          ),
          GoRoute(
            path: '/platform/announcements',
            pageBuilder: (_, state) {
              final noticeId = state.uri.queryParameters['notice_id'];
              final tabIdx = int.tryParse(state.uri.queryParameters['tab'] ?? '') ??
                  getLastSyncedTab('/platform/announcements') ??
                  0;
              return NoTransitionPage(
                key: ValueKey('plat_ann_${noticeId ?? 'all'}'),
                child: DeferredScreen(
                  key: const ValueKey('def_d_core_126'),
                  chunkId: 'd_core',
                  loader: d_core.loadLibrary,
                  builder: (_) => d_core.AnnouncementsScreen(
                    initialNoticeId: noticeId,
                    initialTabIndex: tabIdx,
                  ),
                ),
              );
            },
          ),
          GoRoute(
            path: '/platform/messages',
            pageBuilder: (_, state) => NoTransitionPage(
              child: DeferredScreen(
                key: const ValueKey('def_d_core_127'),
                chunkId: 'd_core',
                loader: d_core.loadLibrary,
                builder: (_) => d_core.MessagingScreen(
                  initialChatId: state.uri.queryParameters['chat_id'],
                  role: 'platform_owner',
                ),
              ),
            ),
          ),
          GoRoute(
            path: '/platform/ai-chat',
            pageBuilder: (_, __) => NoTransitionPage(
              child: DeferredScreen(
                key: const ValueKey('def_d_core_128'),
                chunkId: 'd_core',
                loader: d_core.loadLibrary,
                builder: (_) => d_core.AiChatScreen(launchedFrom: 'platform'),
              ),
            ),
          ),
          GoRoute(path: '/platform/security', redirect: (_, __) => '/platform/profile'),
          GoRoute(
            path: '/platform/profile',
            pageBuilder: (_, state) {
              final tab = int.tryParse(state.uri.queryParameters['tab'] ?? '') ??
                  getLastSyncedTab('/platform/profile') ??
                  0;
              return NoTransitionPage(
                key: const ValueKey('plat_profile'),
                child: DeferredScreen(
                  key: const ValueKey('def_d_core_129'),
                  chunkId: 'd_core',
                  loader: d_core.loadLibrary,
                  builder: (_) => Consumer(
                    builder: (context, ref, _) => d_core.MyProfileScreen(
                      initialTab: tab,
                      onSignOut: () async {
                        await ref.read(platformAuthProvider.notifier).logout();
                        await ref.read(masterAuthProvider.notifier).logout();
                        if (context.mounted) context.go('/login');
                      },
                    ),
                  ),
                ),
              );
            },
          ),
        ],
      ),
    ],
    errorBuilder: (context, state) => _ShamiitNotFoundPage(
      requestedPath: state.uri.path,
    ),
  );
});

class _ShamiitNotFoundPage extends StatelessWidget {
  final String requestedPath;
  const _ShamiitNotFoundPage({required this.requestedPath});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF080D22),
      body: Center(
        child: Container(
          constraints: const BoxConstraints(maxWidth: 520),
          margin: const EdgeInsets.all(24),
          padding: const EdgeInsets.all(32),
          decoration: BoxDecoration(
            color: const Color(0xFF101735),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: const Color(0xFF853BFF).withValues(alpha: 0.35),
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                decoration: BoxDecoration(
                  color: const Color(0xFF853BFF).withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: const Text(
                  'ERROR 404 • PAGE NOT FOUND',
                  style: TextStyle(
                    color: Color(0xFF19D5F2),
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.2,
                  ),
                ),
              ),
              const SizedBox(height: 18),
              const Text(
                'We could not find that route.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 26,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                'The requested path "$requestedPath" does not match an active page, product, or article on SHAMIIT.',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Color(0xFF94A3B8),
                  fontSize: 14,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 24),
              Wrap(
                spacing: 12,
                runSpacing: 10,
                alignment: WrapAlignment.center,
                children: [
                  if (ApiService.isPlatformMode || requestedPath.startsWith('/platform'))
                    ElevatedButton(
                      onPressed: () => context.go('/platform/dashboard'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF853BFF),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                      ),
                      child: const Text('Back to Platform Dashboard'),
                    ),
                  ElevatedButton(
                    onPressed: () => context.go('/'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: (ApiService.isPlatformMode || requestedPath.startsWith('/platform'))
                          ? const Color(0xFF1E293B)
                          : const Color(0xFF853BFF),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                    ),
                    child: const Text('Back to Home'),
                  ),
                  OutlinedButton(
                    onPressed: () => context.go('/store'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFF19D5F2),
                      side: const BorderSide(color: Color(0xFF19D5F2)),
                      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                    ),
                    child: const Text('Browse Software Store'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
