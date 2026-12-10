import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shamiit_core/shamiit_core.dart';
import 'package:master_shamiit_com/shell/master_shell_screen.dart';
import 'package:master_shamiit_com/screens/public/company_home_screen.dart';
import 'package:master_shamiit_com/screens/auth/company_login_screen.dart';
import 'package:master_shamiit_com/screens/auth/partner_activation_screen.dart';
import 'package:master_shamiit_com/screens/partners/master_dashboard_screen.dart';
import 'package:master_shamiit_com/screens/partners/master_analytics_screen.dart';
import 'package:master_shamiit_com/screens/partners/partners_directory_screen.dart';
import 'package:master_shamiit_com/screens/partners/partner_detail_screen.dart';
import 'package:master_shamiit_com/screens/partners/partner_domains_billing_support_screens.dart';
import 'package:master_shamiit_com/screens/workspace/master_profile_screen.dart';
import 'package:master_shamiit_com/screens/workspace/master_calendar_messages_ai_screens.dart';
import 'package:master_shamiit_com/screens/workspace/master_work_leaderboard_screens.dart';
import 'package:master_shamiit_com/screens/operations/master_ops_screens.dart';
import 'package:master_shamiit_com/screens/operations/master_advanced_ops_screens.dart';

class _AuthRouterRefresh extends ChangeNotifier {
  _AuthRouterRefresh(Ref ref) {
    _sub = ref.listen<MasterAuthState>(masterAuthProvider, (_, __) {
      notifyListeners();
    });
  }
  late final ProviderSubscription<MasterAuthState> _sub;

  @override
  void dispose() {
    _sub.close();
    super.dispose();
  }
}

final masterRouterProvider = Provider<GoRouter>((ref) {
  final refresh = _AuthRouterRefresh(ref);
  ref.onDispose(refresh.dispose);

  return GoRouter(
    initialLocation: '/',
    refreshListenable: refresh,
    redirect: (context, state) {
      final auth = ref.read(masterAuthProvider);
      if (auth.isLoading) return null;
      final loc = state.matchedLocation;
      final isPublic = loc == '/' || loc == '/login' || loc == '/activate-partner';

      if (!auth.isAuthenticated && !isPublic) {
        return '/login';
      }
      if (auth.isAuthenticated && loc == '/login') {
        return '/console/dashboard';
      }
      return null;
    },
    routes: [
      GoRoute(
        path: '/',
        builder: (context, state) => const CompanyHomeScreen(),
      ),
      GoRoute(
        path: '/login',
        builder: (context, state) => const CompanyLoginScreen(),
      ),
      GoRoute(
        path: '/activate-partner',
        builder: (context, state) => PartnerActivationScreen(
          initialToken: state.uri.queryParameters['token'],
        ),
      ),
      ShellRoute(
        builder: (context, state, child) => MasterShellScreen(child: child),
        routes: [
          GoRoute(path: '/console/dashboard', builder: (_, __) => const MasterDashboardScreen()),
          GoRoute(path: '/console/partners', builder: (_, __) => const PartnersDirectoryScreen()),
          GoRoute(
            path: '/console/partners/:id',
            builder: (_, state) => PartnerDetailScreen(partnerId: state.pathParameters['id'] ?? ''),
          ),
          GoRoute(path: '/console/domains', builder: (_, __) => const PartnerDomainsScreen()),
          GoRoute(path: '/console/billing', builder: (_, __) => const PartnerBillingScreen()),
          GoRoute(path: '/console/analytics', builder: (_, __) => const MasterAnalyticsScreen()),
          GoRoute(path: '/console/support-sessions', builder: (_, __) => const PartnerSupportSessionsScreen()),
          GoRoute(path: '/console/api-gateway', builder: (_, __) => const MasterApiGatewayScreen()),
          GoRoute(path: '/console/compliance', builder: (_, __) => const MasterComplianceScreen()),
          GoRoute(path: '/console/backups', builder: (_, __) => const MasterBackupsScreen()),
          GoRoute(path: '/console/work', builder: (_, __) => const MasterWorkScreen()),
          GoRoute(path: '/console/calendar', builder: (_, __) => const MasterCalendarScreen()),
          GoRoute(path: '/console/messages', builder: (_, __) => const MasterMessagesScreen()),
          GoRoute(path: '/console/ai-chat', builder: (_, __) => const MasterAiChatScreen()),
          GoRoute(path: '/console/leaderboard', builder: (_, __) => const MasterLeaderboardScreen()),
          GoRoute(path: '/console/tickets', builder: (_, __) => const MasterTicketsScreen()),
          GoRoute(path: '/console/contact-queries', builder: (_, __) => const MasterContactQueriesScreen()),
          GoRoute(path: '/console/announcements', builder: (_, __) => const MasterAnnouncementsScreen()),
          GoRoute(path: '/console/notifications', builder: (_, __) => const MasterNotificationsScreen()),
          GoRoute(path: '/console/users', builder: (_, __) => const MasterUsersScreen()),
          GoRoute(path: '/console/roles', builder: (_, __) => const MasterRolesScreen()),
          GoRoute(path: '/console/hr', builder: (_, __) => const MasterHrScreen()),
          GoRoute(path: '/console/audit-logs', builder: (_, __) => const MasterAuditLogsScreen()),
          GoRoute(path: '/console/vault', builder: (_, __) => const MasterVaultScreen()),
          GoRoute(path: '/console/infra', builder: (_, __) => const MasterInfraScreen()),
          GoRoute(path: '/console/lookups', builder: (_, __) => const MasterLookupsScreen()),
          GoRoute(path: '/console/config', builder: (_, __) => const MasterConfigScreen()),
          GoRoute(path: '/console/profile', builder: (_, __) => const MasterProfileScreen()),
        ],
      ),
    ],
  );
});
