import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shamiit_core/shamiit_core.dart';
import 'package:master_shamiit_com/platform/platform_providers.dart';
import 'package:master_shamiit_com/platform/platform_shell_screen.dart';
import 'package:master_shamiit_com/platform/screens/platform_analytics_screen.dart';
import 'package:master_shamiit_com/platform/screens/platform_compliance_screen.dart';
import 'package:master_shamiit_com/platform/screens/platform_config_screen.dart';
import 'package:master_shamiit_com/platform/screens/platform_dashboard_screen.dart';
import 'package:master_shamiit_com/platform/screens/platform_data_backups_screen.dart';
import 'package:master_shamiit_com/platform/screens/platform_domains_screen.dart';
import 'package:master_shamiit_com/platform/screens/platform_institute_detail_screen.dart';
import 'package:master_shamiit_com/platform/screens/platform_institute_register_screen.dart';
import 'package:master_shamiit_com/platform/screens/platform_institutes_screen.dart';
import 'package:master_shamiit_com/platform/screens/platform_login_screen.dart';
import 'package:master_shamiit_com/platform/screens/platform_subscriptions_screen.dart';
import 'package:master_shamiit_com/platform/screens/platform_support_sessions_screen.dart';
import 'package:master_shamiit_com/platform/screens/platform_tickets_screen.dart';
import 'package:master_shamiit_com/platform/screens/platform_identity_hub_screen.dart';
import 'package:master_shamiit_com/platform/screens/platform_payment_bridge_screen.dart';
import 'package:master_shamiit_com/platform/screens/platform_sms_gateway_screen.dart';
import 'package:master_shamiit_com/platform/screens/platform_website_studio_screen.dart';
import 'package:master_shamiit_com/admin/tickets/contact_queries_screen.dart';
import 'package:master_shamiit_com/admin/tickets/live_chat_screen.dart';
import 'package:master_shamiit_com/admin/recruit/hr_overview_screen.dart';
import 'package:master_shamiit_com/admin/recruit/recruitment_screen.dart';
import 'package:master_shamiit_com/admin/recruit/hr_onboarding_screen.dart';
import 'package:master_shamiit_com/admin/recruit/hr_training_screen.dart';
import 'package:master_shamiit_com/admin/recruit/hr_policies_screen.dart';
import 'package:master_shamiit_com/admin/config/system_config_screen.dart';
import 'package:master_shamiit_com/screens/finance/finance_suite_screen.dart';
import 'screens/public/company_home_screen.dart';
import 'screens/public/solutions_industries_portfolio_screens.dart';
import 'screens/public/products_about_screens.dart';
import 'screens/public/contact_booking_screens.dart';
import 'screens/public/careers_project_screens.dart';
import 'screens/public/shop_cart_screens.dart';
import 'screens/auth/company_login_screen.dart';
import 'screens/auth/partner_activation_screen.dart';

final masterRootNavigatorKey = GlobalKey<NavigatorState>(debugLabel: 'masterRoot');
final platformShellKey = GlobalKey<NavigatorState>(debugLabel: 'platformShell');

class _MasterRouterNotifier extends ChangeNotifier {
  final Ref _ref;
  _MasterRouterNotifier(this._ref) {
    _ref.listen<PlatformAuthState>(platformAuthProvider, (_, __) => notifyListeners());
    _ref.listen<MasterAuthState>(masterAuthProvider, (_, __) => notifyListeners());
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
        '/cart',
        '/checkout',
        '/faq',
        '/blog',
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
        '/forgot-password',
        '/otp-verification',
        '/reset-password',
        '/password-reset-success',
        '/platform/forgot-password',
        '/platform/otp-verification',
        '/platform/reset-password',
        '/platform/password-reset-success',
      };
      if (cleanPath != path) {
        return cleanPath;
      }
      if (cleanPath == '/login' || cleanPath == '/platform/login') {
        return isAuth ? '/platform/dashboard' : null;
      }
      if (cleanPath.isEmpty ||
          publicAuthPaths.contains(cleanPath) ||
          cleanPath.startsWith('/product/') ||
          cleanPath.startsWith('/blog/') ||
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
      if (path.startsWith('/console/')) return path.replaceFirst('/console/', '/platform/');
      if (path.startsWith('/admin/hr/')) return path.replaceFirst('/admin/hr/', '/platform/hr/');

      if (!isAuth && (path.startsWith('/platform') || path.startsWith('/meet'))) {
        return '/login';
      }
      return null;
    },
    routes: [
      GoRoute(path: '/', builder: (_, __) => const CompanyHomeScreen()),
      GoRoute(path: '/solutions', builder: (_, __) => const SolutionsScreen(mode: 'solutions')),
      GoRoute(path: '/service', builder: (_, __) => const SolutionsScreen(mode: 'service')),
      GoRoute(
        path: '/software-development',
        builder: (_, __) => const SolutionsScreen(
          initialCategory: 'core-software',
          pageTitleOverride: 'Software',
          mode: 'software',
        ),
      ),
      GoRoute(
        path: '/game-development',
        builder: (_, __) => const SolutionsScreen(
          initialCategory: 'gaming',
          pageTitleOverride: 'Game & Interactive',
          mode: 'gaming',
        ),
      ),
      GoRoute(path: '/products', builder: (_, __) => const ProductsScreen()),
      GoRoute(
        path: '/product/:slug',
        builder: (_, state) =>
            ProductsScreen(productSlug: state.pathParameters['slug']),
      ),
      GoRoute(
        path: '/apna-school',
        builder: (_, __) => const ProductsScreen(productSlug: 'apna-school'),
      ),
      GoRoute(
        path: '/meri-gym',
        builder: (_, __) => const ProductsScreen(productSlug: 'meri-gym'),
      ),
      GoRoute(
        path: '/apni-coaching',
        builder: (_, __) => const ProductsScreen(productSlug: 'apni-coaching'),
      ),
      GoRoute(
        path: '/school-erp',
        builder: (_, __) => const ProductsScreen(productSlug: 'school-erp'),
      ),
      GoRoute(
        path: '/kisan-mitra',
        builder: (_, __) => const ProductsScreen(productSlug: 'kisan-mitra'),
      ),
      GoRoute(
        path: '/offcampuscareer',
        builder: (_, __) =>
            const ProductsScreen(productSlug: 'offcampuscareer'),
      ),
      GoRoute(
        path: '/parth-ai',
        builder: (_, __) => const ProductsScreen(productSlug: 'parth-ai'),
      ),
      GoRoute(
        path: '/desktop-games',
        builder: (_, __) => const ProductsScreen(productSlug: 'desktop-games'),
      ),
      GoRoute(
        path: '/apni-coaching-product-key',
        builder: (_, __) => const ProductsScreen(productSlug: 'apni-coaching-product-key'),
      ),
      GoRoute(
        path: '/apni-coaching-product-key-2',
        builder: (_, __) => const ProductsScreen(productSlug: 'apni-coaching-product-key'),
      ),
      GoRoute(
        path: '/meri-gym-national-product-key',
        builder: (_, __) => const ProductsScreen(productSlug: 'meri-gym-india-lifetime-license-key'),
      ),
      GoRoute(
        path: '/meri-gym-global-activation-key',
        builder: (_, __) => const ProductsScreen(productSlug: 'meri-gym-global-lifetime-product-license-international-edition'),
      ),
      GoRoute(
        path: '/apna-school-lifetime-license-activation-key-official-product',
        builder: (_, __) => const ProductsScreen(productSlug: 'apna-school-lifetime-license'),
      ),
      GoRoute(
        path: '/kisan-mitra-moat',
        builder: (_, __) => const BlogDetailScreen(slug: 'kisan-mitra-moat'),
      ),
      GoRoute(path: '/shop', builder: (_, __) => const ShopStoreScreen()),
      GoRoute(path: '/cart', builder: (_, __) => const CartCheckoutScreen()),
      GoRoute(path: '/checkout', builder: (_, __) => const CartCheckoutScreen()),
      GoRoute(path: '/faq', builder: (_, __) => const FaqPageScreen()),
      GoRoute(path: '/industries', builder: (_, __) => const IndustriesScreen()),
      GoRoute(path: '/portfolio', builder: (_, __) => const PortfolioScreen()),
      GoRoute(path: '/about', builder: (_, __) => const AboutScreen()),
      GoRoute(
        path: '/testimonial',
        builder: (_, __) => const AboutScreen(highlightDifferentiators: true),
      ),
      GoRoute(path: '/contact', builder: (_, __) => const ContactScreen()),
      GoRoute(
        path: '/book-a-meeting',
        builder: (_, __) => const BookMeetingScreen(),
      ),
      GoRoute(path: '/careers', builder: (_, __) => const CareersScreen()),
      GoRoute(
        path: '/start-a-project',
        builder: (_, __) => const StartProjectScreen(),
      ),
      GoRoute(
        path: '/blog',
        builder: (_, __) => const BlogListScreen(),
      ),
      GoRoute(
        path: '/blog/:slug',
        builder: (_, state) =>
            BlogDetailScreen(slug: state.pathParameters['slug'] ?? ''),
      ),
      GoRoute(
        path: '/generative-ai-adoption-in-indian-smes-where-it-pays-back-and-where-it-does-not',
        builder: (_, __) => const BlogDetailScreen(
            slug: 'generative-ai-adoption-in-indian-smes-where-it-pays-back-and-where-it-does-not'),
      ),
      GoRoute(
        path: '/beyond-graphics-how-ai-is-changing-game-design-testing-and-player-retention',
        builder: (_, __) => const BlogDetailScreen(
            slug: 'beyond-graphics-how-ai-is-changing-game-design-testing-and-player-retention'),
      ),
      GoRoute(
        path: '/low-code-no-code-in-2026-faster-apps-without-losing-control',
        builder: (_, __) => const BlogDetailScreen(
            slug: 'low-code-no-code-in-2026-faster-apps-without-losing-control'),
      ),
      GoRoute(
        path: '/ai-native-development-why-ai-as-an-add-on-is-already-obsolete',
        builder: (_, __) => const BlogDetailScreen(
            slug: 'ai-native-development-why-ai-as-an-add-on-is-already-obsolete'),
      ),
      GoRoute(
        path: '/agentic-ai-how-autonomous-ai-agents-are-rewriting-the-software-development-lifecycle',
        builder: (_, __) => const BlogDetailScreen(
            slug: 'agentic-ai-how-autonomous-ai-agents-are-rewriting-the-software-development-lifecycle'),
      ),
      GoRoute(
        path: '/top-15-benefits-of-school-erp-software-in-2026',
        builder: (_, __) => const BlogDetailScreen(
            slug: 'top-15-benefits-of-school-erp-software-in-2026'),
      ),
      GoRoute(
        path: '/shamiit-at-lead-with-cloud-advancing-digital-transformation-together',
        builder: (_, __) => const BlogDetailScreen(
            slug: 'shamiit-at-lead-with-cloud-advancing-digital-transformation-together'),
      ),
      GoRoute(
        path: '/why-schools-need-erp-in-2026',
        builder: (_, __) =>
            const BlogDetailScreen(slug: 'why-schools-need-erp-in-2026'),
      ),
      GoRoute(
        path: '/the-ultimate-smart-erp-solution-for-schools-colleges-institutes-edushamiit',
        builder: (_, __) => const BlogDetailScreen(
            slug: 'the-ultimate-smart-erp-solution-for-schools-colleges-institutes-edushamiit'),
      ),
      GoRoute(
        path: '/10-leadership-qualities-that-define-vinay-prem-upadhyay-the-execution-driven-ceo-of-shamiit',
        builder: (_, __) => const BlogDetailScreen(
            slug: '10-leadership-qualities-that-define-vinay-prem-upadhyay-the-execution-driven-ceo-of-shamiit'),
      ),
      GoRoute(
        path: '/shamiit-leadership-team-founders-of-shami-innovation-and-technologies-llp',
        builder: (_, __) => const BlogDetailScreen(
            slug: 'shamiit-leadership-team-founders-of-shami-innovation-and-technologies-llp'),
      ),
      GoRoute(
        path: '/shamiit-story-how-shami-innovation-and-technologies-llp-built-a-self-funded-business-ecosystem-from-scratch',
        builder: (_, __) => const BlogDetailScreen(
            slug: 'shamiit-story-how-shami-innovation-and-technologies-llp-built-a-self-funded-business-ecosystem-from-scratch'),
      ),
      GoRoute(
        path: '/privacy-policy',
        builder: (_, __) =>
            const PublicInfoPageScreen(pageKey: 'privacy-policy'),
      ),
      GoRoute(
        path: '/app-privacy-policy',
        builder: (_, __) =>
            const PublicInfoPageScreen(pageKey: 'app-privacy-policy'),
      ),
      GoRoute(
        path: '/terms-of-service',
        builder: (_, __) =>
            const PublicInfoPageScreen(pageKey: 'terms-of-service'),
      ),
      GoRoute(
        path: '/refund-policy',
        builder: (_, __) =>
            const PublicInfoPageScreen(pageKey: 'refund-policy'),
      ),
      GoRoute(
        path: '/disclaimer',
        builder: (_, __) => const PublicInfoPageScreen(pageKey: 'disclaimer'),
      ),
      GoRoute(path: '/login', builder: (_, __) => const CompanyLoginScreen()),
      GoRoute(path: '/platform/login', builder: (_, __) => const PlatformLoginScreen()),
      GoRoute(
        path: '/meet/:meetingRef',
        builder: (context, state) {
          final meetingRef = state.pathParameters['meetingRef'] ?? '';
          final token = state.uri.queryParameters['token'];
          final start = state.uri.queryParameters['start'] == '1';
          return MeetingRoomScreen(
            meetingRef: meetingRef,
            launchToken: token,
            startIfHost: start,
          );
        },
      ),
      GoRoute(
        path: '/forgot-password',
        builder: (_, __) => const SharedForgotPasswordScreen(
          isAdmin: true,
          systemName: 'SHAMIIT Cloud',
          systemTagline: 'Master Control Plane • Company Owner Portal',
          authApiPrefix: '/auth',
          loginRoute: '/login',
          resetPasswordRoute: '/reset-password',
        ),
      ),
      GoRoute(
        path: '/otp-verification',
        builder: (_, state) {
          final args = state.extra as Map<String, dynamic>?;
          final email = args?['email'] as String? ?? '';
          final isLogin = args?['isLogin'] as bool? ?? false;
          return Consumer(
            builder: (context, ref, _) => SharedOtpVerificationScreen(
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
                  return const OtpLoginResult(
                    success: true,
                    redirectRoute: '/platform/dashboard',
                  );
                }
                return OtpLoginResult(
                  success: false,
                  mfaRequired: mState.mfaRequired,
                  error: mState.error,
                );
              },
            ),
          );
        },
      ),
      GoRoute(
        path: '/reset-password',
        builder: (_, state) {
          final args = state.extra as Map<String, dynamic>?;
          final email = args?['email'] as String? ?? '';
          final otp = args?['otp'] as String?;
          return SharedResetPasswordScreen(
            email: email,
            otp: otp,
            isAdmin: true,
            systemName: 'SHAMIIT Cloud',
            systemTagline: 'Master Control Plane • Company Owner Portal',
            authApiPrefix: '/auth',
            loginRoute: '/login',
            resetSuccessRoute: '/password-reset-success',
            enforceStrongPassword: true,
          );
        },
      ),
      GoRoute(
        path: '/password-reset-success',
        builder: (_, __) => const SharedPasswordResetSuccessScreen(
          isAdmin: true,
          loginRoute: '/login',
        ),
      ),
      GoRoute(
        path: '/platform/forgot-password',
        builder: (_, __) => const SharedForgotPasswordScreen(
          isAdmin: true,
          systemName: 'SHAMIIT Cloud',
          systemTagline: 'Platform Operations Control Plane',
          authApiPrefix: '/platform/auth',
          loginRoute: '/platform/login',
          resetPasswordRoute: '/platform/reset-password',
        ),
      ),
      GoRoute(
        path: '/platform/otp-verification',
        builder: (_, state) {
          final args = state.extra as Map<String, dynamic>?;
          final email = args?['email'] as String? ?? '';
          final isLogin = args?['isLogin'] as bool? ?? false;
          return Consumer(
            builder: (context, ref, _) => SharedOtpVerificationScreen(
              email: email,
              isLogin: isLogin,
              isAdmin: true,
              systemName: 'SHAMIIT Cloud',
              systemTagline: 'Platform Operations Control Plane',
              authApiPrefix: '/platform/auth',
              loginRoute: '/platform/login',
              resetPasswordRoute: '/platform/reset-password',
              onVerifyLoginOtp: (mail, otp) async {
                final ok = await ref
                    .read(platformAuthProvider.notifier)
                    .loginWithOtp(mail, otp);
                final pState = ref.read(platformAuthProvider);
                if (ok) {
                  return const OtpLoginResult(
                    success: true,
                    redirectRoute: '/platform/dashboard',
                  );
                }
                return OtpLoginResult(
                  success: false,
                  mfaRequired: pState.mfaRequired,
                  error: pState.error,
                );
              },
            ),
          );
        },
      ),
      GoRoute(
        path: '/platform/reset-password',
        builder: (_, state) {
          final args = state.extra as Map<String, dynamic>?;
          final email = args?['email'] as String? ?? '';
          final otp = args?['otp'] as String?;
          return SharedResetPasswordScreen(
            email: email,
            otp: otp,
            isAdmin: true,
            systemName: 'SHAMIIT Cloud',
            systemTagline: 'Platform Operations Control Plane',
            authApiPrefix: '/platform/auth',
            loginRoute: '/platform/login',
            resetSuccessRoute: '/platform/password-reset-success',
            enforceStrongPassword: true,
          );
        },
      ),
      GoRoute(
        path: '/platform/password-reset-success',
        builder: (_, __) => const SharedPasswordResetSuccessScreen(
          isAdmin: true,
          loginRoute: '/platform/login',
        ),
      ),
      GoRoute(
        path: '/activate-partner',
        builder: (_, state) => PartnerActivationScreen(
          initialToken: state.uri.queryParameters['token'],
        ),
      ),
      ShellRoute(
        navigatorKey: platformShellKey,
        builder: (_, __, child) => PlatformShellScreen(child: child),
        routes: [
          GoRoute(path: '/platform', redirect: (_, __) => '/platform/dashboard'),
          GoRoute(
            path: '/platform/dashboard',
            pageBuilder: (_, __) => const NoTransitionPage(child: PlatformDashboardScreen()),
          ),
          GoRoute(
            path: '/platform/institutes',
            pageBuilder: (_, __) => const NoTransitionPage(child: PlatformInstitutesScreen()),
          ),
          GoRoute(
            path: '/platform/institutes/register',
            pageBuilder: (_, __) => const NoTransitionPage(child: PlatformInstituteRegisterScreen()),
          ),
          GoRoute(
            path: '/platform/institutes/:instituteId',
            pageBuilder: (_, state) => NoTransitionPage(
              key: ValueKey('plat_sch_${state.pathParameters['instituteId']}'),
              child: PlatformInstituteDetailScreen(instituteId: state.pathParameters['instituteId']!),
            ),
          ),
          GoRoute(
            path: '/platform/institutes/:instituteId/users',
            pageBuilder: (_, state) => NoTransitionPage(
              key: ValueKey('plat_sch_usr_${state.pathParameters['instituteId']}'),
              child: PlatformInstituteDetailScreen(
                instituteId: state.pathParameters['instituteId']!,
              ),
            ),
          ),
          GoRoute(
            path: '/platform/users',
            pageBuilder: (_, __) => const NoTransitionPage(child: AdminUsersScreen()),
          ),
          GoRoute(
            path: '/platform/roles',
            pageBuilder: (_, state) {
              final tab = int.tryParse(state.uri.queryParameters['tab'] ?? '0') ?? 0;
              return NoTransitionPage(
                key: ValueKey('plat_roles_$tab'),
                child: AdminRolesScreen(initialTab: tab),
              );
            },
          ),
          GoRoute(
            path: '/platform/subscriptions',
            pageBuilder: (_, state) => NoTransitionPage(
              key: ValueKey('plat_sub_${state.uri.queryParameters['institute_id'] ?? ''}'),
              child: PlatformSubscriptionsScreen(
                initialTab: 1,
                initialInstituteId: state.uri.queryParameters['institute_id'],
              ),
            ),
          ),
          GoRoute(
            path: '/platform/subscriptions/plans',
            pageBuilder: (_, state) => NoTransitionPage(
              key: ValueKey('plat_plans_${state.uri.queryParameters['institute_id'] ?? ''}'),
              child: PlatformSubscriptionsScreen(
                initialTab: 0,
                initialInstituteId: state.uri.queryParameters['institute_id'],
              ),
            ),
          ),
          GoRoute(
            path: '/platform/billing',
            pageBuilder: (_, state) => NoTransitionPage(
              key: ValueKey('plat_bill_${state.uri.queryParameters['institute_id'] ?? ''}'),
              child: PlatformSubscriptionsScreen(
                initialTab: 2,
                initialInstituteId: state.uri.queryParameters['institute_id'],
              ),
            ),
          ),
          GoRoute(
            path: '/platform/analytics',
            pageBuilder: (_, state) {
              final tab = int.tryParse(state.uri.queryParameters['tab'] ?? '0') ?? 0;
              return NoTransitionPage(
                key: ValueKey('plat_analytics_$tab'),
                child: PlatformAnalyticsScreen(initialTab: tab),
              );
            },
          ),
          GoRoute(path: '/platform/analytics/revenue', redirect: (_, __) => '/platform/analytics?tab=0'),
          GoRoute(path: '/platform/analytics/usage', redirect: (_, __) => '/platform/analytics?tab=1'),
          GoRoute(
            path: '/platform/support-sessions',
            pageBuilder: (_, state) => NoTransitionPage(
              key: ValueKey('plat_ss_${state.uri.queryParameters['institute_id'] ?? ''}'),
              child: PlatformSupportSessionsScreen(
                preselectedInstituteId: state.uri.queryParameters['institute_id'],
              ),
            ),
          ),
          GoRoute(
            path: '/platform/support-sessions/:id',
            pageBuilder: (_, state) => NoTransitionPage(
              key: ValueKey('plat_ss_det_${state.pathParameters['id']}'),
              child: PlatformSupportSessionsScreen(detailSessionId: state.pathParameters['id']!),
            ),
          ),
          GoRoute(
            path: '/platform/audit-logs',
            pageBuilder: (_, __) => const NoTransitionPage(child: AuditLogScreen()),
          ),
          GoRoute(
            path: '/platform/config',
            pageBuilder: (_, __) => const NoTransitionPage(child: PlatformConfigScreen()),
          ),
          GoRoute(
            path: '/platform/website',
            pageBuilder: (_, state) {
              final tab = int.tryParse(state.uri.queryParameters['tab'] ?? '0') ?? 0;
              return NoTransitionPage(
                key: ValueKey('plat_website_$tab'),
                child: PlatformWebsiteStudioScreen(initialTab: tab),
              );
            },
          ),
          GoRoute(
            path: '/platform/system-config',
            pageBuilder: (_, __) => const NoTransitionPage(child: AdminSystemConfigScreen()),
          ),
          GoRoute(
            path: '/platform/domains',
            pageBuilder: (_, state) => NoTransitionPage(
              key: ValueKey('plat_dom_${state.uri.queryParameters['institute_id'] ?? 'all'}'),
              child: PlatformDomainsScreen(preselectedInstituteId: state.uri.queryParameters['institute_id']),
            ),
          ),
          GoRoute(
            path: '/platform/data-management',
            pageBuilder: (_, __) => const NoTransitionPage(child: PlatformDataBackupsScreen(initialTab: 0)),
          ),
          GoRoute(
            path: '/platform/backups',
            pageBuilder: (_, __) => const NoTransitionPage(child: PlatformDataBackupsScreen(initialTab: 1)),
          ),
          GoRoute(
            path: '/platform/data-management/deletions',
            pageBuilder: (_, __) => const NoTransitionPage(child: PlatformDataBackupsScreen(initialTab: 2)),
          ),
          GoRoute(
            path: '/platform/data-management/integrity',
            pageBuilder: (_, __) => const NoTransitionPage(child: PlatformDataBackupsScreen(initialTab: 3)),
          ),
          GoRoute(
            path: '/platform/tickets',
            pageBuilder: (_, __) => const NoTransitionPage(child: PlatformTicketsScreen()),
          ),
          GoRoute(path: '/platform/support', redirect: (_, __) => '/platform/tickets'),
          GoRoute(
            path: '/platform/contact-queries',
            pageBuilder: (_, __) => const NoTransitionPage(child: ContactQueriesScreen()),
          ),
          GoRoute(
            path: '/platform/live-chat',
            pageBuilder: (_, __) => const NoTransitionPage(child: LiveChatSupportScreen()),
          ),
          GoRoute(
            path: '/platform/hr/overview',
            pageBuilder: (_, __) => const NoTransitionPage(child: HROverviewScreen()),
          ),
          GoRoute(
            path: '/platform/hr/recruitment',
            pageBuilder: (_, __) => const NoTransitionPage(child: RecruitmentScreen()),
          ),
          GoRoute(
            path: '/platform/hr/onboarding',
            pageBuilder: (_, __) => const NoTransitionPage(child: HROnboardingScreen()),
          ),
          GoRoute(
            path: '/platform/hr/training',
            pageBuilder: (_, __) => const NoTransitionPage(child: HRTrainingScreen()),
          ),
          GoRoute(
            path: '/platform/hr/policies',
            pageBuilder: (_, __) => const NoTransitionPage(child: HRPoliciesScreen()),
          ),
          GoRoute(
            path: '/platform/hr/attendance',
            pageBuilder: (_, state) {
              final tab = int.tryParse(state.uri.queryParameters['tab'] ?? '1') ?? 1;
              return NoTransitionPage(
                key: ValueKey('plat_att_$tab'),
                child: AttendanceManagementScreen(initialTab: tab),
              );
            },
          ),
          GoRoute(
            path: '/platform/hr/payroll',
            pageBuilder: (_, __) => const NoTransitionPage(child: StaffSalaryManagementScreen()),
          ),
          GoRoute(path: '/platform/salary', redirect: (_, __) => '/platform/hr/payroll'),
          GoRoute(
            path: '/platform/finance',
            pageBuilder: (_, state) {
              final tab = int.tryParse(state.uri.queryParameters['tab'] ?? '0') ?? 0;
              final activeOrgId =
                  ref.read(masterAuthProvider).user?['institute_id']?.toString() ??
                  ref.read(platformAuthProvider).user?['institute_id']?.toString() ??
                  '00000000-0000-0000-0000-000000000001';
              return NoTransitionPage(
                key: ValueKey('plat_fin_$tab'),
                child: FinanceSuiteScreen(
                  initialTab: tab,
                  instituteId: activeOrgId,
                ),
              );
            },
          ),
          GoRoute(
            path: '/platform/offices',
            pageBuilder: (_, state) {
              final tab = int.tryParse(state.uri.queryParameters['tab'] ?? '0') ?? 0;
              return NoTransitionPage(
                key: ValueKey('plat_off_$tab'),
                child: CampusManagementScreen(initialTab: tab),
              );
            },
          ),
          GoRoute(path: '/platform/campus', redirect: (_, __) => '/platform/offices'),
          GoRoute(
            path: '/platform/meetings',
            pageBuilder: (_, state) {
              final tab = int.tryParse(state.uri.queryParameters['tab'] ?? '0') ?? 0;
              return NoTransitionPage(
                key: ValueKey('plat_meet_$tab'),
                child: LiveClassManagementScreen(initialTabIndex: tab),
              );
            },
          ),
          GoRoute(path: '/platform/live-classes', redirect: (_, __) => '/platform/meetings'),
          GoRoute(
            path: '/platform/lms',
            pageBuilder: (_, __) => const NoTransitionPage(
              child: LmsHomeScreen(
                courseRoutePrefix: '/platform/lms/course',
                studioRoute: '/platform/lms/studio',
                xpRoute: '/platform/leaderboard',
                isStaffOverride: true,
              ),
            ),
          ),
          GoRoute(
            path: '/platform/lms/studio',
            pageBuilder: (_, state) {
              final tab = int.tryParse(state.uri.queryParameters['tab'] ?? '0') ?? 0;
              return NoTransitionPage(
                key: ValueKey('plat_lms_studio_$tab'),
                child: LmsTeacherStudioScreen(
                  courseRoutePrefix: '/platform/lms/course',
                  discoverRoute: '/platform/lms',
                  initialMainTab: tab,
                ),
              );
            },
          ),
          GoRoute(
            path: '/platform/lms/course/:courseId',
            pageBuilder: (_, state) => NoTransitionPage(
              key: ValueKey('plat_lms_c_${state.pathParameters['courseId']}'),
              child: LmsCourseDetailScreen(
                courseId: state.pathParameters['courseId'] ?? '',
                initialTopicId: state.uri.queryParameters['topic_id'],
              ),
            ),
          ),
          GoRoute(
            path: '/platform/modules',
            pageBuilder: (_, state) {
              final tab = int.tryParse(state.uri.queryParameters['tab'] ?? '0') ?? 0;
              return NoTransitionPage(
                key: ValueKey('plat_mod_$tab'),
                child: ModuleToggleScreen(initialTab: tab),
              );
            },
          ),
          GoRoute(path: '/platform/compliance', redirect: (_, __) => '/platform/compliance/documents'),
          GoRoute(
            path: '/platform/compliance/documents',
            pageBuilder: (_, __) => const NoTransitionPage(child: PlatformComplianceScreen(initialTab: 0)),
          ),
          GoRoute(
            path: '/platform/compliance/agreements',
            pageBuilder: (_, __) => const NoTransitionPage(child: PlatformComplianceScreen(initialTab: 1)),
          ),
          GoRoute(
            path: '/platform/compliance/data-requests',
            pageBuilder: (_, __) => const NoTransitionPage(child: PlatformComplianceScreen(initialTab: 2)),
          ),
          GoRoute(
            path: '/platform/compliance/retention',
            pageBuilder: (_, __) => const NoTransitionPage(child: PlatformComplianceScreen(initialTab: 3)),
          ),
          GoRoute(
            path: '/platform/compliance/governance',
            pageBuilder: (_, __) => const NoTransitionPage(child: PlatformComplianceScreen(initialTab: 4)),
          ),
          GoRoute(
            path: '/platform/notifications',
            pageBuilder: (_, __) => const NoTransitionPage(child: AlertsNotificationsScreen()),
          ),
          GoRoute(
            path: '/platform/infra',
            pageBuilder: (_, __) => const NoTransitionPage(child: AdminInfraMonitorScreen()),
          ),
          GoRoute(
            path: '/platform/apis',
            pageBuilder: (_, __) => const NoTransitionPage(child: ApisScreen()),
          ),
          GoRoute(
            path: '/platform/lookups',
            pageBuilder: (_, __) => const NoTransitionPage(child: LookupManagementScreen()),
          ),
          GoRoute(
            path: '/platform/work',
            pageBuilder: (_, state) {
              final tab = int.tryParse(state.uri.queryParameters['tab'] ?? '0') ?? 0;
              return NoTransitionPage(
                key: ValueKey('plat_work_$tab'),
                child: WorkManagementScreen(initialTabIndex: tab),
              );
            },
          ),
          GoRoute(path: '/platform/work/board', pageBuilder: (_, __) => const NoTransitionPage(child: WorkManagementScreen(initialTabIndex: 0))),
          GoRoute(path: '/platform/work/list', pageBuilder: (_, __) => const NoTransitionPage(child: WorkManagementScreen(initialTabIndex: 1))),
          GoRoute(path: '/platform/work/backlog', pageBuilder: (_, __) => const NoTransitionPage(child: WorkManagementScreen(initialTabIndex: 2))),
          GoRoute(path: '/platform/work/sprints', pageBuilder: (_, __) => const NoTransitionPage(child: WorkManagementScreen(initialTabIndex: 3))),
          GoRoute(path: '/platform/work/team', pageBuilder: (_, __) => const NoTransitionPage(child: WorkManagementScreen(initialTabIndex: 4))),
          GoRoute(
            path: '/platform/leaderboard',
            pageBuilder: (_, state) {
              final tab = parseXpTabIndex(state.uri.queryParameters['tab']);
              final pUser = ref.read(platformAuthProvider).user ?? ref.read(masterAuthProvider).user;
              return NoTransitionPage(
                key: ValueKey('plat_xp_$tab'),
                child: LeaderboardXpScreen(
                  initialTabIndex: tab,
                  routeBasePath: '/platform/leaderboard',
                  currentUserId: pUser?['id']?.toString(),
                  currentUserRole: pUser?['role']?.toString() ?? 'company_owner',
                ),
              );
            },
          ),
          GoRoute(path: '/platform/documents', pageBuilder: (_, __) => const NoTransitionPage(child: DocumentsScreen())),
          GoRoute(path: '/platform/vault', pageBuilder: (_, __) => const NoTransitionPage(child: VaultSecretsScreen())),
          GoRoute(path: '/platform/identity', pageBuilder: (context, state) => const NoTransitionPage(child: PlatformIdentityHubScreen())),
          GoRoute(
            path: '/platform/payment-bridge',
            pageBuilder: (context, state) => NoTransitionPage(
              child: PlatformPaymentBridgeScreen(preselectedOrgId: state.uri.queryParameters['org_id']),
            ),
          ),
          GoRoute(
            path: '/platform/sms-gateway',
            pageBuilder: (context, state) => NoTransitionPage(
              child: PlatformSmsGatewayScreen(preselectedOrgId: state.uri.queryParameters['org_id']),
            ),
          ),
          GoRoute(path: '/platform/calendar', pageBuilder: (_, __) => const NoTransitionPage(child: UniversalCalendarScreen())),
          GoRoute(path: '/platform/announcements', pageBuilder: (_, __) => const NoTransitionPage(child: AnnouncementsScreen())),
          GoRoute(
            path: '/platform/messages',
            pageBuilder: (_, state) => NoTransitionPage(
              child: MessagingScreen(
                initialChatId: state.uri.queryParameters['chat_id'],
                role: 'platform_owner',
              ),
            ),
          ),
          GoRoute(
            path: '/platform/ai-chat',
            pageBuilder: (_, __) => const NoTransitionPage(child: AiChatScreen(launchedFrom: 'platform')),
          ),
          GoRoute(path: '/platform/security', redirect: (_, __) => '/platform/profile'),
          GoRoute(
            path: '/platform/profile',
            pageBuilder: (_, __) => NoTransitionPage(
              child: Consumer(
                builder: (context, ref, _) => MyProfileScreen(
                  onSignOut: () async {
                    await ref.read(platformAuthProvider.notifier).logout();
                    await ref.read(masterAuthProvider.notifier).logout();
                    if (context.mounted) context.go('/login');
                  },
                ),
              ),
            ),
          ),
        ],
      ),
    ],
  );
});
