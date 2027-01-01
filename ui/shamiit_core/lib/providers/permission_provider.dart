import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../config/app_config.dart';
import '../services/api_service.dart';

/// Legacy permission key aliases so older code and newer 5-dimension keys resolve uniformly.
const Map<String, List<String>> _kLegacyPermissionAliases = {
  'attendance.view': ['attendance.screen.main.view', 'attendance.screen.main.read'],
  'attendance.edit': ['attendance.screen.main.update', 'attendance.screen.main.create', 'attendance.feature.mark_attendance'],
  'attendance.export': ['attendance.feature.export'],
  'live_chat.view': ['live_chat.screen.main.view', 'live_chat.screen.main.read'],
  'live_chat.reply': ['live_chat.feature.reply', 'live_chat.screen.main.update'],
  'live_chat.assign': ['live_chat.feature.assign_agent', 'live_chat.feature.manage_agents_teams'],
  'live_chat.manage_settings': ['live_chat.screen.main.tab.settings.view', 'live_chat.screen.main.tab.widget_setup.view'],
  'contact_queries.view': ['contact_management.screen.main.view', 'contact_management.screen.main.read'],
  'contact_queries.manage': ['contact_management.screen.main.update', 'contact_management.feature.assign'],
  'message_queue.view': ['notices.screen.main.tab.message_queue.view'],
  'message_queue.manage': ['notices.feature.send_mq', 'notices.feature.manage_mq_config'],
  'xp.view': ['leaderboard_xp.screen.main.view', 'leaderboard_xp.screen.main.read'],
  'xp.manage': ['leaderboard_xp.screen.main.update', 'leaderboard_xp.feature.award_xp'],
};

/// Shared canonical Platform Console RBAC evaluator used by `PermissionState`,
/// `PlatformAuthState`, `MasterAuthState`, and `AppRouter`.
class PlatformRbacHelper {
  static const Map<String, String> legacyManageMap = {
    'users': 'platform.users.manage',
    'roles': 'platform.roles.manage',
    'institutes': 'platform.institutes.update',
    'domains': 'platform.domains.manage',
    'modules': 'platform.modules.manage',
    'subscriptions': 'platform.subscriptions.manage',
    'billing': 'platform.billing.manage',
    'support': 'platform.support.approve',
    'tickets': 'platform.tickets.manage',
    'compliance': 'platform.compliance.manage',
    'data': 'platform.data.manage',
    'vault': 'platform.vault.manage',
    'lookups': 'platform.lookups.manage',
    'configuration': 'platform.configuration.manage',
    'notifications': 'platform.notifications.manage',
    'security': 'platform.security.manage',
    'work': 'platform.work.manage',
    'calendar': 'platform.calendar.manage',
    'infra': 'platform.configuration.manage',
    'apis': 'platform.configuration.manage',
    'website': 'platform.configuration.manage',
    'analytics': 'platform.analytics.read',
  };

  static bool hasPermission(
    String key, {
    required Set<String> permissions,
    Set<String> denied = const {},
    bool isOwner = false,
  }) {
    if (key.isEmpty) return false;
    if (isOwner || permissions.contains('*')) return true;
    if (denied.contains(key)) return false;
    if (permissions.contains(key)) return true;

    if (key.startsWith('platform.')) {
      final parts = key.split('.');
      if (parts.length >= 3) {
        final mod = parts[1];
        if (parts.length == 3 && parts[2] == 'read') {
          if (permissions.contains('platform.$mod.crud.read') &&
              !denied.contains('platform.$mod.crud.read')) {
            return true;
          }
          final tabPref = 'platform.$mod.tab.';
          if (permissions.any((p) => p.startsWith(tabPref) && !denied.contains(p))) {
            return true;
          }
          if (mod == 'ai' &&
              permissions.contains('platform.ai.use') &&
              !denied.contains('platform.ai.use')) {
            return true;
          }
          return false;
        }
        if (parts.length == 4 && parts[2] == 'crud') {
          final action = parts[3];
          if (action == 'read') {
            if (permissions.contains('platform.$mod.read') &&
                !denied.contains('platform.$mod.read')) {
              return true;
            }
            final tabPref = 'platform.$mod.tab.';
            if (permissions.any((p) => p.startsWith(tabPref) && !denied.contains(p))) {
              return true;
            }
            if (mod == 'ai' &&
                permissions.contains('platform.ai.use') &&
                !denied.contains('platform.ai.use')) {
              return true;
            }
            return false;
          }
          if (permissions.contains('platform.$mod.$action') &&
              !denied.contains('platform.$mod.$action')) {
            return true;
          }
          if (permissions.contains('platform.$mod.manage') &&
              !denied.contains('platform.$mod.manage')) {
            return true;
          }
          final leg = legacyManageMap[mod];
          if (leg != null && permissions.contains(leg) && !denied.contains(leg)) {
            return true;
          }
          return false;
        }
        if (parts.length >= 4 && (parts[2] == 'tab' || parts[2] == 'feature')) {
          if (permissions.contains('platform.$mod.manage') &&
              !denied.contains('platform.$mod.manage')) {
            return true;
          }
          final leg = legacyManageMap[mod];
          if (leg != null && permissions.contains(leg) && !denied.contains(leg)) {
            return true;
          }
          return false;
        }
      }
    }
    return false;
  }

  static bool hasAny(
    Iterable<String> keys, {
    required Set<String> permissions,
    Set<String> denied = const {},
    bool isOwner = false,
  }) {
    if (isOwner || permissions.contains('*')) return true;
    for (final k in keys) {
      if (hasPermission(k, permissions: permissions, denied: denied, isOwner: isOwner)) {
        return true;
      }
    }
    return false;
  }

  static const Map<String, List<String>> _exactRoutePerms = {
    '/platform/profile': [],
    '/platform/dashboard': ['platform.dashboard.read', 'platform.dashboard.crud.read'],
    '/platform/approvals': ['platform.approvals.read', 'platform.approvals.crud.read'],
    '/platform/ai-chat': ['platform.ai.use', 'platform.ai.crud.read'],
    '/platform/antigravity': ['platform.configuration.read', 'platform.ai.use', 'platform.ai.crud.read'],
    '/platform/work/board': ['platform.work.tab.board.view'],
    '/platform/work/list': ['platform.work.tab.list.view'],
    '/platform/work/backlog': ['platform.work.tab.backlog.view'],
    '/platform/work/sprints': ['platform.work.tab.sprints.view'],
    '/platform/work/team': ['platform.work.tab.team.view'],
    '/platform/work': [
      'platform.work.read',
      'platform.work.crud.read',
      'platform.work.tab.board.view',
      'platform.work.tab.list.view',
      'platform.work.tab.backlog.view',
      'platform.work.tab.sprints.view',
      'platform.work.tab.team.view',
    ],
    '/platform/calendar': ['platform.calendar.read', 'platform.calendar.crud.read'],
    '/platform/messages': ['platform.messages.read', 'platform.messages.crud.read'],
    '/platform/meetings': ['platform.meetings.read', 'platform.meetings.crud.read'],
    '/platform/lms/studio': ['platform.lms.studio.read', 'platform.lms.crud.create', 'platform.lms.crud.update'],
    '/platform/lms': ['platform.lms.read', 'platform.lms.crud.read', 'platform.lms.studio.read'],
    '/platform/leaderboard': [
      'platform.leaderboard.read',
      'platform.leaderboard.crud.read',
      'platform.leaderboard.tab.overview.view',
      'platform.leaderboard.tab.rankings.view',
      'platform.leaderboard.tab.salary_increment.view',
    ],
    '/platform/documents': ['platform.documents.read', 'platform.documents.crud.read'],
    '/platform/contact-queries': ['platform.contact_queries.read', 'platform.contact_queries.crud.read'],
    '/platform/live-chat': ['platform.live_chat.read', 'platform.live_chat.crud.read'],
    '/platform/hr/overview': ['platform.hr.read', 'platform.hr.crud.read'],
    '/platform/hr/attendance': ['platform.hr.attendance.read', 'platform.hr.read'],
    '/platform/hr/payroll': ['platform.hr.payroll.read', 'platform.hr.read'],
    '/platform/hr/recruitment': ['platform.hr.recruitment.read', 'platform.hr.read'],
    '/platform/hr/onboarding': ['platform.hr.onboarding.read', 'platform.hr.read'],
    '/platform/hr/training': ['platform.hr.training.read', 'platform.hr.read'],
    '/platform/hr/policies': ['platform.hr.policies.read', 'platform.hr.read'],
    '/platform/hr': ['platform.hr.read', 'platform.hr.crud.read'],
    '/platform/finance': ['platform.finance.read', 'platform.finance.crud.read'],
    '/platform/space-booking': [
      'platform.offices.tab.booking.view',
      'platform.offices.read',
      'platform.offices.crud.read',
    ],
    '/platform/offices': [
      'platform.offices.read',
      'platform.offices.crud.read',
      'platform.offices.tab.offices.view',
      'platform.offices.tab.booking.view',
      'platform.offices.tab.maintenance.view',
      'platform.offices.tab.safety.view',
      'platform.offices.tab.devices.view',
      'platform.offices.tab.utilities.view',
    ],
    '/platform/partners/hub': [
      'platform.partners_hub.read',
      'platform.partners_hub.crud.read',
      'partner.application.view',
      'platform.partners_hub.tab.dashboard.view',
      'platform.partners_hub.tab.applications.view',
      'platform.partners_hub.tab.kyc.view',
      'platform.partners_hub.tab.loans.view',
      'platform.partners_hub.tab.zones.view',
      'platform.partners_hub.tab.activation.view',
      'platform.partners_hub.tab.settings.view',
      'platform.partners_hub.tab.audit_reports.view',
    ],
    '/platform/institutes/register': ['platform.institutes.onboard.read', 'platform.institutes.create'],
    '/platform/institutes': ['platform.institutes.read', 'platform.institutes.crud.read'],
    '/platform/domains': ['platform.domains.read', 'platform.domains.crud.read'],
    '/platform/modules': [
      'platform.modules.read',
      'platform.modules.crud.read',
      'platform.modules.tab.all_modules.view',
      'platform.modules.tab.categories.view',
      'platform.modules.tab.assign_modules.view',
      'platform.modules.tab.module_requests.view',
    ],
    '/platform/subscriptions/plans': ['platform.subscriptions.tab.plans.view'],
    '/platform/billing': ['platform.subscriptions.tab.billing.view'],
    '/platform/subscriptions': [
      'platform.subscriptions.read',
      'platform.subscriptions.crud.read',
      'platform.subscriptions.tab.plans.view',
      'platform.subscriptions.tab.subscriptions.view',
      'platform.subscriptions.tab.billing.view',
      'platform.subscriptions.tab.coupons.view',
    ],
    '/platform/analytics': [
      'platform.analytics.read',
      'platform.analytics.crud.read',
      'platform.analytics.tab.overview.view',
      'platform.analytics.tab.usage.view',
      'platform.analytics.tab.cohorts.view',
      'platform.analytics.tab.partners_risk.view',
    ],
    '/platform/support-sessions': ['platform.support.read', 'platform.support.crud.read'],
    '/platform/tickets': ['platform.tickets.read', 'platform.tickets.crud.read'],
    '/platform/compliance/documents': ['platform.compliance.tab.documents.view'],
    '/platform/compliance/agreements': ['platform.compliance.tab.agreements.view'],
    '/platform/compliance/data-requests': ['platform.compliance.tab.data_requests.view'],
    '/platform/compliance/retention': ['platform.compliance.tab.retention.view'],
    '/platform/compliance/governance': ['platform.compliance.tab.governance.view'],
    '/platform/compliance': [
      'platform.compliance.read',
      'platform.compliance.crud.read',
      'platform.compliance.tab.documents.view',
      'platform.compliance.tab.agreements.view',
      'platform.compliance.tab.data_requests.view',
      'platform.compliance.tab.retention.view',
      'platform.compliance.tab.governance.view',
    ],
    '/platform/data-management/deletions': ['platform.data.tab.deletions.view'],
    '/platform/data-management/integrity': ['platform.data.tab.integrity.view'],
    '/platform/backups': ['platform.data.tab.backups.view'],
    '/platform/data-management': [
      'platform.data.read',
      'platform.data.crud.read',
      'platform.data.tab.storage.view',
      'platform.data.tab.backups.view',
      'platform.data.tab.deletions.view',
      'platform.data.tab.integrity.view',
    ],
    '/platform/users': ['platform.users.read', 'platform.users.crud.read'],
    '/platform/roles': [
      'platform.roles.read',
      'platform.roles.crud.read',
      'platform.roles.tab.roles.view',
      'platform.roles.tab.hierarchy.view',
      'platform.roles.tab.assign_permissions.view',
      'platform.roles.tab.drafted_permissions.view',
      'platform.roles.tab.user_overrides.view',
    ],
    '/platform/vault': ['platform.vault.read', 'platform.vault.crud.read'],
    '/platform/identity': [
      'platform.identity.read',
      'platform.identity.crud.read',
      'platform.identity.tab.organizations.view',
      'platform.identity.tab.identities.view',
      'platform.identity.tab.claim_simulator.view',
      'platform.identity.tab.service_clients.view',
    ],
    '/platform/payment-bridge': [
      'platform.payment_bridge.read',
      'platform.payment_bridge.crud.read',
      'platform.payment_bridge.tab.terminals.view',
      'platform.payment_bridge.tab.notifications.view',
      'platform.payment_bridge.tab.intents.view',
      'platform.payment_bridge.tab.webhooks.view',
    ],
    '/platform/sms-gateway': [
      'platform.sms_gateway.read',
      'platform.sms_gateway.crud.read',
      'platform.sms_gateway.tab.devices.view',
      'platform.sms_gateway.tab.sims.view',
      'platform.sms_gateway.tab.queue.view',
      'platform.sms_gateway.tab.webhooks.view',
    ],
    '/platform/infra': [
      'platform.infra.read',
      'platform.infra.crud.read',
      'platform.infra.tab.overview.view',
      'platform.infra.tab.containers.view',
      'platform.infra.tab.db_redis_red.view',
      'platform.infra.tab.institutions.view',
    ],
    '/platform/apis': ['platform.apis.read', 'platform.apis.crud.read'],
    '/platform/lookups': ['platform.lookups.read', 'platform.lookups.crud.read'],
    '/platform/config': [
      'platform.configuration.read',
      'platform.configuration.crud.read',
      'platform.configuration.tab.general.view',
      'platform.configuration.tab.security.view',
      'platform.configuration.tab.providers.view',
      'platform.configuration.tab.operations.view',
      'platform.configuration.tab.versions.view',
      'platform.configuration.tab.lookups.view',
    ],
    '/platform/website': [
      'platform.website.read',
      'platform.website.crud.read',
      'platform.website.tab.header_footer.view',
      'platform.website.tab.pages.view',
      'platform.website.tab.products.view',
      'platform.website.tab.store.view',
      'platform.website.tab.services.view',
      'platform.website.tab.blogs_legal_faqs.view',
      'platform.website.tab.bookings.view',
      'platform.website.tab.enquiries.view',
      'platform.website.tab.careers.view',
      'platform.website.tab.seo_redirects.view',
    ],
    '/platform/announcements': ['platform.announcements.read', 'platform.announcements.crud.read'],
    '/platform/notifications': ['platform.notifications.read', 'platform.notifications.crud.read'],
    '/platform/audit-logs': ['platform.audit.read', 'platform.audit.crud.read'],
    '/platform/security': ['platform.security.read', 'platform.security.crud.read'],
  };

  static const Map<String, Map<String, String>> _tabIndexKeyMap = {
    '/platform/roles': {
      '0': 'platform.roles.tab.roles.view',
      '1': 'platform.roles.tab.hierarchy.view',
      '2': 'platform.roles.tab.assign_permissions.view',
      '3': 'platform.roles.tab.drafted_permissions.view',
      '4': 'platform.roles.tab.user_overrides.view',
    },
    '/platform/modules': {
      '0': 'platform.modules.tab.all_modules.view',
      '1': 'platform.modules.tab.categories.view',
      '2': 'platform.modules.tab.assign_modules.view',
      '3': 'platform.modules.tab.module_requests.view',
    },
    '/platform/subscriptions': {
      '0': 'platform.subscriptions.tab.plans.view',
      '1': 'platform.subscriptions.tab.subscriptions.view',
      '2': 'platform.subscriptions.tab.billing.view',
      '3': 'platform.subscriptions.tab.coupons.view',
    },
    '/platform/analytics': {
      '0': 'platform.analytics.tab.overview.view',
      '1': 'platform.analytics.tab.usage.view',
      '2': 'platform.analytics.tab.cohorts.view',
      '3': 'platform.analytics.tab.partners_risk.view',
    },
    '/platform/config': {
      '0': 'platform.configuration.tab.general.view',
      '1': 'platform.configuration.tab.security.view',
      '2': 'platform.configuration.tab.providers.view',
      '3': 'platform.configuration.tab.operations.view',
      '4': 'platform.configuration.tab.versions.view',
      '5': 'platform.configuration.tab.lookups.view',
    },
    '/platform/website': {
      '0': 'platform.website.tab.header_footer.view',
      '1': 'platform.website.tab.pages.view',
      '2': 'platform.website.tab.products.view',
      '3': 'platform.website.tab.store.view',
      '4': 'platform.website.tab.services.view',
      '5': 'platform.website.tab.blogs_legal_faqs.view',
      '6': 'platform.website.tab.bookings.view',
      '7': 'platform.website.tab.enquiries.view',
      '8': 'platform.website.tab.careers.view',
      '9': 'platform.website.tab.seo_redirects.view',
    },
    '/platform/identity': {
      '0': 'platform.identity.tab.organizations.view',
      '1': 'platform.identity.tab.identities.view',
      '2': 'platform.identity.tab.claim_simulator.view',
      '3': 'platform.identity.tab.service_clients.view',
    },
    '/platform/payment-bridge': {
      '0': 'platform.payment_bridge.tab.terminals.view',
      '1': 'platform.payment_bridge.tab.notifications.view',
      '2': 'platform.payment_bridge.tab.intents.view',
      '3': 'platform.payment_bridge.tab.webhooks.view',
    },
    '/platform/sms-gateway': {
      '0': 'platform.sms_gateway.tab.devices.view',
      '1': 'platform.sms_gateway.tab.sims.view',
      '2': 'platform.sms_gateway.tab.queue.view',
      '3': 'platform.sms_gateway.tab.webhooks.view',
    },
    '/platform/infra': {
      '0': 'platform.infra.tab.overview.view',
      '1': 'platform.infra.tab.containers.view',
      '2': 'platform.infra.tab.db_redis_red.view',
      '3': 'platform.infra.tab.institutions.view',
    },
    '/platform/offices': {
      '0': 'platform.offices.tab.offices.view',
      '2': 'platform.offices.tab.booking.view',
      '3': 'platform.offices.tab.maintenance.view',
      '4': 'platform.offices.tab.safety.view',
      '5': 'platform.offices.tab.devices.view',
      '6': 'platform.offices.tab.utilities.view',
    },
    '/platform/partners/hub': {
      '0': 'platform.partners_hub.tab.dashboard.view',
      '1': 'platform.partners_hub.tab.applications.view',
      '2': 'platform.partners_hub.tab.kyc.view',
      '3': 'platform.partners_hub.tab.loans.view',
      '4': 'platform.partners_hub.tab.zones.view',
      '5': 'platform.partners_hub.tab.activation.view',
      '6': 'platform.partners_hub.tab.settings.view',
      '7': 'platform.partners_hub.tab.audit_reports.view',
    },
  };

  static bool canAccessRoute(
    String rawPath, {
    Map<String, String> queryParams = const {},
    required Set<String> permissions,
    Set<String> denied = const {},
    bool isOwner = false,
  }) {
    if (isOwner || permissions.contains('*')) return true;
    final clean = rawPath.split('?').first.split('#').first.trim();
    final norm = (clean.length > 1 && clean.endsWith('/'))
        ? clean.substring(0, clean.length - 1)
        : clean;
    if (norm.isEmpty || norm == '/platform' || norm == '/platform/profile') {
      return true;
    }

    // Specific tab check when query ?tab=N is present on a tabbed route
    final tabIdx = queryParams['tab'];
    final tabMap = _tabIndexKeyMap[norm];
    if (tabIdx != null && tabMap != null && tabMap.containsKey(tabIdx)) {
      final specificTabKey = tabMap[tabIdx]!;
      if (denied.contains(specificTabKey)) return false;
      // Check if user has this specific tab or legacy manage permission
      if (hasPermission(specificTabKey, permissions: permissions, denied: denied, isOwner: isOwner)) {
        return true;
      }
      // If user lacks this specific tab, only deny if this route uses granular tabs or module read isn't granted
      return false;
    }

    // Longest-prefix match against _exactRoutePerms
    final sortedKeys = _exactRoutePerms.keys.toList()
      ..sort((a, b) => b.length.compareTo(a.length));
    for (final k in sortedKeys) {
      if (norm == k || norm.startsWith('$k/')) {
        final requiredList = _exactRoutePerms[k]!;
        if (requiredList.isEmpty) return true;
        if (hasAny(requiredList, permissions: permissions, denied: denied, isOwner: isOwner)) {
          return true;
        }
        // For path-based sub-tab routes (e.g. /platform/compliance/documents), also allow
        // when explicit module `.read` is directly granted without any sibling tab restriction.
        if (requiredList.length == 1 && requiredList.first.contains('.tab.')) {
          final mod = requiredList.first.split('.')[1];
          final directRead = 'platform.$mod.read';
          final hasExplicitRead =
              (permissions.contains(directRead) && !denied.contains(directRead)) ||
              (permissions.contains('platform.$mod.crud.read') && !denied.contains('platform.$mod.crud.read'));
          final hasAnyExplicitTab = permissions.any((p) => p.startsWith('platform.$mod.tab.'));
          if (hasExplicitRead && !hasAnyExplicitTab && !denied.contains(requiredList.first)) {
            return true;
          }
        }
        return false;
      }
    }
    return false;
  }

  /// If a user lacks access to a specific `?tab=X` on a route they CAN otherwise access,
  /// returns the first permitted `?tab=Y` for that route; otherwise returns null.
  static String? firstPermittedTabQueryRoute(
    String rawPath, {
    required Set<String> permissions,
    Set<String> denied = const {},
    bool isOwner = false,
  }) {
    final clean = rawPath.split('?').first.split('#').first.trim();
    final norm = (clean.length > 1 && clean.endsWith('/'))
        ? clean.substring(0, clean.length - 1)
        : clean;
    final tabMap = _tabIndexKeyMap[norm];
    if (tabMap == null) return null;
    for (final entry in tabMap.entries) {
      if (hasPermission(entry.value, permissions: permissions, denied: denied, isOwner: isOwner)) {
        return '$norm?tab=${entry.key}';
      }
    }
    return null;
  }

  static const List<String> _orderedFallbackRoutes = [
    '/platform/dashboard',
    '/platform/approvals',
    '/platform/institutes',
    '/platform/partners/hub',
    '/platform/subscriptions',
    '/platform/subscriptions/plans',
    '/platform/billing',
    '/platform/subscriptions?tab=3',
    '/platform/domains',
    '/platform/modules',
    '/platform/analytics',
    '/platform/tickets',
    '/platform/support-sessions',
    '/platform/work/board',
    '/platform/work/list',
    '/platform/work/backlog',
    '/platform/work/sprints',
    '/platform/work/team',
    '/platform/calendar',
    '/platform/messages',
    '/platform/meetings',
    '/platform/lms',
    '/platform/lms/studio',
    '/platform/leaderboard',
    '/platform/documents',
    '/platform/contact-queries',
    '/platform/live-chat',
    '/platform/hr/overview',
    '/platform/hr/attendance',
    '/platform/hr/payroll',
    '/platform/hr/recruitment',
    '/platform/hr/onboarding',
    '/platform/hr/training',
    '/platform/hr/policies',
    '/platform/finance',
    '/platform/offices',
    '/platform/compliance/documents',
    '/platform/compliance/agreements',
    '/platform/compliance/data-requests',
    '/platform/compliance/retention',
    '/platform/compliance/governance',
    '/platform/data-management',
    '/platform/backups',
    '/platform/data-management/deletions',
    '/platform/data-management/integrity',
    '/platform/users',
    '/platform/roles',
    '/platform/vault',
    '/platform/identity',
    '/platform/payment-bridge',
    '/platform/sms-gateway',
    '/platform/infra',
    '/platform/apis',
    '/platform/lookups',
    '/platform/config',
    '/platform/website',
    '/platform/announcements',
    '/platform/notifications',
    '/platform/audit-logs',
    '/platform/security',
    '/platform/ai-chat',
    '/platform/profile',
  ];

  /// Optional hook wired by master_app's PlatformAuthNotifier so role/override
  /// mutations in shamiit_core immediately refresh PlatformAuthState & GoRouter.
  static Future<void> Function()? onPlatformRbacMutated;

  static String? resolvePlatformTabKeyByLabel(String normRoute, String label) {
    final tabMap = _tabIndexKeyMap[normRoute];
    if (tabMap == null) return null;
    final slug = label
        .toLowerCase()
        .replaceAll('&', '')
        .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    if (normRoute == '/platform/roles') {
      const m = {
        'roles': 'platform.roles.tab.roles.view',
        'role_hierarchy': 'platform.roles.tab.hierarchy.view',
        'assign_permissions': 'platform.roles.tab.assign_permissions.view',
        'drafted_permissions': 'platform.roles.tab.drafted_permissions.view',
        'user_overrides': 'platform.roles.tab.user_overrides.view',
      };
      return m[slug];
    }
    if (normRoute == '/platform/modules') {
      const m = {
        'all_modules': 'platform.modules.tab.all_modules.view',
        'categories': 'platform.modules.tab.categories.view',
        'module_categories': 'platform.modules.tab.categories.view',
        'assign_to_partners': 'platform.modules.tab.assign_modules.view',
        'assign_modules': 'platform.modules.tab.assign_modules.view',
        'module_requests': 'platform.modules.tab.module_requests.view',
      };
      return m[slug];
    }
    for (final k in tabMap.values) {
      if (k.contains('.$slug.')) return k;
    }
    return null;
  }

  static String firstPermittedRoute({
    required Set<String> permissions,
    Set<String> denied = const {},
    bool isOwner = false,
  }) {
    if (isOwner || permissions.contains('*')) return '/platform/dashboard';
    for (final r in _orderedFallbackRoutes) {
      final parsed = Uri.tryParse(r);
      final rPath = parsed?.path ?? r;
      final rQuery = parsed?.queryParameters ?? const <String, String>{};
      if (canAccessRoute(rPath, queryParams: rQuery, permissions: permissions, denied: denied, isOwner: isOwner)) {
        if (rQuery.isEmpty) {
          final tabRedirect = firstPermittedTabQueryRoute(
            rPath,
            permissions: permissions,
            denied: denied,
            isOwner: isOwner,
          );
          if (tabRedirect != null) return tabRedirect;
        }
        return r;
      }
    }
    return '/platform/profile';
  }
}

/// Dynamic effective permissions resolved for the signed-in user and active institute.
class PermissionState {
  final bool isLoading;
  final bool isLoaded;
  final String? roleId;
  final String roleName;
  final String roleCode;
  final String displayName;
  final bool isSystemRoot;
  final bool inheritPermissions;
  final String portalAccess;
  final String defaultScope;
  final int permVersion;
  final Set<String> allowedKeys;
  final Set<String> deniedKeys;
  final Map<String, String> scopesByKey;
  final Set<String> screens;
  final Set<String> tabs;
  final Set<String> features;
  final Set<String> routes;
  final Map<String, dynamic> crud;
  final String? activeInstituteId;
  final String? error;

  const PermissionState({
    this.isLoading = false,
    this.isLoaded = false,
    this.roleId,
    this.roleName = 'unknown',
    this.roleCode = '',
    this.displayName = '',
    this.isSystemRoot = false,
    this.inheritPermissions = false,
    this.portalAccess = 'ADMIN',
    this.defaultScope = 'SELF',
    this.permVersion = 1,
    this.allowedKeys = const {},
    this.deniedKeys = const {},
    this.scopesByKey = const {},
    this.screens = const {},
    this.tabs = const {},
    this.features = const {},
    this.routes = const {},
    this.crud = const {},
    this.activeInstituteId,
    this.error,
  });

  PermissionState copyWith({
    bool? isLoading,
    bool? isLoaded,
    String? roleId,
    String? roleName,
    String? roleCode,
    String? displayName,
    bool? isSystemRoot,
    bool? inheritPermissions,
    String? portalAccess,
    String? defaultScope,
    int? permVersion,
    Set<String>? allowedKeys,
    Set<String>? deniedKeys,
    Map<String, String>? scopesByKey,
    Set<String>? screens,
    Set<String>? tabs,
    Set<String>? features,
    Set<String>? routes,
    Map<String, dynamic>? crud,
    String? activeInstituteId,
    String? error,
  }) {
    return PermissionState(
      isLoading: isLoading ?? this.isLoading,
      isLoaded: isLoaded ?? this.isLoaded,
      roleId: roleId ?? this.roleId,
      roleName: roleName ?? this.roleName,
      roleCode: roleCode ?? this.roleCode,
      displayName: displayName ?? this.displayName,
      isSystemRoot: isSystemRoot ?? this.isSystemRoot,
      inheritPermissions: inheritPermissions ?? this.inheritPermissions,
      portalAccess: portalAccess ?? this.portalAccess,
      defaultScope: defaultScope ?? this.defaultScope,
      permVersion: permVersion ?? this.permVersion,
      allowedKeys: allowedKeys ?? this.allowedKeys,
      deniedKeys: deniedKeys ?? this.deniedKeys,
      scopesByKey: scopesByKey ?? this.scopesByKey,
      screens: screens ?? this.screens,
      tabs: tabs ?? this.tabs,
      features: features ?? this.features,
      routes: routes ?? this.routes,
      crud: crud ?? this.crud,
      activeInstituteId: activeInstituteId ?? this.activeInstituteId,
      error: error,
    );
  }

  factory PermissionState.fromJson(Map<String, dynamic> data, {String? activeInstituteId}) {
    Set<String> toSet(dynamic raw) {
      if (raw is Iterable) {
        return raw.map((e) => e.toString()).where((e) => e.isNotEmpty).toSet();
      }
      return {};
    }

    final rawScopes = data['scopes_by_key'];
    final Map<String, String> scopes = {};
    if (rawScopes is Map) {
      rawScopes.forEach((k, v) {
        if (k != null && v != null) scopes[k.toString()] = v.toString();
      });
    }

    final rawCrud = data['crud'];
    final Map<String, dynamic> crudMap = rawCrud is Map ? Map<String, dynamic>.from(rawCrud) : {};

    return PermissionState(
      isLoading: false,
      isLoaded: true,
      roleId: data['role_id']?.toString(),
      roleName: (data['role_name'] ?? 'unknown').toString(),
      roleCode: (data['role_code'] ?? '').toString(),
      displayName: (data['display_name'] ?? '').toString(),
      isSystemRoot: data['is_system_root'] == true,
      inheritPermissions: data['inherit_permissions'] == true,
      portalAccess: (data['portal_access'] ?? 'ADMIN').toString(),
      defaultScope: (data['default_scope'] ?? 'SELF').toString(),
      permVersion: int.tryParse((data['perm_version'] ?? 1).toString()) ?? 1,
      allowedKeys: toSet(data['allowed_keys']),
      deniedKeys: toSet(data['denied_keys']),
      scopesByKey: scopes,
      screens: toSet(data['screens']),
      tabs: toSet(data['tabs']),
      features: toSet(data['features']),
      routes: toSet(data['routes']),
      crud: crudMap,
      activeInstituteId: activeInstituteId,
      error: null,
    );
  }

  bool get hasCrossInstitutionAccess =>
      ApiService.isPlatformMode &&
      (isSystemRoot || canUseFeature('platform.feature.switch_institution'));

  /// Core permission check against canonical keys + legacy aliases + Platform RBAC rules.
  bool hasPermission(String permissionKey) {
    if (permissionKey.isEmpty) return false;
    if (isSystemRoot) return true;
    if (deniedKeys.contains(permissionKey)) return false;
    if (permissionKey.startsWith('platform.') || permissionKey.startsWith('partner.')) {
      return PlatformRbacHelper.hasPermission(
        permissionKey,
        permissions: allowedKeys,
        denied: deniedKeys,
        isOwner: isSystemRoot,
      );
    }
    if (allowedKeys.contains('*') || allowedKeys.contains(permissionKey)) return true;

    final aliases = _kLegacyPermissionAliases[permissionKey];
    if (aliases != null) {
      for (final alias in aliases) {
        if (!deniedKeys.contains(alias) && allowedKeys.contains(alias)) {
          return true;
        }
      }
    }
    return false;
  }

  bool hasAnyPermission(List<String> keys) {
    if (isSystemRoot) return true;
    for (final k in keys) {
      if (hasPermission(k)) return true;
    }
    return false;
  }

  bool hasAllPermissions(List<String> keys) {
    if (isSystemRoot) return true;
    for (final k in keys) {
      if (!hasPermission(k)) return false;
    }
    return true;
  }

  bool canViewScreen(String screenKeyOrPermission) {
    if (isSystemRoot) return true;
    if (screens.contains(screenKeyOrPermission)) return true;
    if (screenKeyOrPermission.endsWith('.view')) {
      return hasPermission(screenKeyOrPermission);
    }
    return hasPermission('$screenKeyOrPermission.view');
  }

  bool canViewTab(String tabKey) {
    if (isSystemRoot) return true;
    if (tabs.contains(tabKey)) return true;
    if (tabKey.endsWith('.view')) {
      return hasPermission(tabKey);
    }
    return hasPermission('$tabKey.view');
  }

  /// Checks sidebar sub-tab visibility using route-to-module mapping + label slug.
  bool canViewTabByRouteAndLabel(String baseRoute, String label) {
    if (isSystemRoot || !isLoaded) return true;
    final normRoute = baseRoute.split('?').first;
    if (normRoute.startsWith('/platform/')) {
      final k = PlatformRbacHelper.resolvePlatformTabKeyByLabel(normRoute, label);
      if (k != null) return hasPermission(k);
      return canAccessRoute(baseRoute);
    }
    if (!canAccessRoute(baseRoute)) return false;

    const routePrefixes = <String, String>{
      '/admin/roles': 'roles_permissions.screen.main.tab.',
      '/admin/live-chat': 'live_chat.screen.main.tab.',
      '/admin/contact-queries': 'contact_management.screen.main.tab.',
      '/admin/announcements': 'notices.screen.main.tab.',
      '/admin/config': 'system_config.screen.main.tab.',
      '/admin/modules': 'modules_mgmt.screen.main.tab.',
      '/admin/attendance': 'attendance.screen.main.tab.',
      '/admin/live-classes': 'live_classes.screen.main.tab.',
      '/admin/library': 'library_catalog.screen.main.tab.',
      '/admin/hostel': 'hostel_mgmt.screen.main.tab.',
      '/admin/visitors': 'visitors.screen.main.tab.',
      '/admin/inventory': 'inventory.screen.main.tab.',
      '/admin/campus': 'campus.screen.main.tab.',
      '/admin/exams': 'exam_system.screen.list.tab.',
      '/admin/results-assessment': 'results_assessment.screen.main.tab.',
      '/admin/leaderboard-xp': 'leaderboard_xp.screen.main.tab.',
      '/admin/work': 'work_management.screen.main.tab.',
      '/admin/classes': 'classes.screen.main.tab.',
      '/admin/fleet': 'bus_tracking.screen.vehicles.tab.',
      '/admin/driver-management': 'bus_tracking.screen.drivers.tab.',
      '/admin/route-management': 'bus_tracking.screen.routes.tab.',
    };

    final prefix = routePrefixes[normRoute];
    if (prefix == null) return true;

    final rawSlug = label
        .toLowerCase()
        .replaceAll('&', '')
        .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');

    const slugAliases = <String, List<String>>{
      'chatbot_ai_settings': ['ai_assistant'],
      'reports_analytics': ['reports'],
      'roles': ['roles_list', 'roles'],
      'role_hierarchy': ['hierarchy', 'role_hierarchy'],
      'assign_permissions': ['assign_permissions'],
      'drafted_permissions': ['drafted_permissions'],
    };

    final candidates = <String>[rawSlug, ...?slugAliases[rawSlug]];
    for (final s in candidates) {
      if (deniedKeys.contains('$prefix$s.view')) return false;
    }

    final hasScreenTabs = tabs.any((t) => t.startsWith(prefix));
    if (!hasScreenTabs) return true;

    for (final s in candidates) {
      if (tabs.contains('$prefix$s.view')) return true;
    }
    return false;
  }

  bool canUseFeature(String featureKey) {
    if (isSystemRoot) return true;
    if (features.contains(featureKey)) return true;
    return hasPermission(featureKey);
  }

  bool _canCrud(String screenKey, String action) {
    if (isSystemRoot) return true;
    if (screenKey.startsWith('platform.')) {
      final mod = screenKey.split('.')[1];
      if (hasPermission('platform.$mod.crud.$action')) return true;
      if (hasPermission('platform.$mod.$action')) return true;
    }
    final key = screenKey.endsWith('.$action') ? screenKey : '$screenKey.$action';
    if (hasPermission(key)) return true;

    final modKey = screenKey.startsWith('platform.') ? screenKey.split('.')[1] : screenKey;
    final entry = crud[screenKey] ?? crud[modKey];
    if (entry is List) {
      return entry.map((e) => e.toString().toLowerCase()).contains(action);
    } else if (entry is Map) {
      return entry[action] == true;
    }
    return false;
  }

  bool canCreate(String screenKey) => _canCrud(screenKey, 'create');
  bool canRead(String screenKey) => _canCrud(screenKey, 'read');
  bool canUpdate(String screenKey) => _canCrud(screenKey, 'update');
  bool canDelete(String screenKey) => _canCrud(screenKey, 'delete');

  String scopeFor(String permissionKey) {
    if (isSystemRoot) return 'ALL_INSTITUTES';
    return scopesByKey[permissionKey] ?? defaultScope;
  }

  /// Dynamic route matcher supporting exact routes, parameterized routes (`/:id`),
  /// and nested sub-paths (e.g. `/admin/hr/policies` or `/admin/inventory/...`).
  bool canAccessRoute(String route) {
    if (isSystemRoot) return true;
    if (!isLoaded) return false;

    final clean = route.split('?').first.split('#').first.trim();
    if (clean.isEmpty || clean == '/') return true;
    final norm = clean.endsWith('/') && clean.length > 1 ? clean.substring(0, clean.length - 1) : clean;

    if (norm.startsWith('/platform/')) {
      Map<String, String> qp = const {};
      final qIdx = route.indexOf('?');
      if (qIdx != -1) {
        try {
          qp = Uri.splitQueryString(route.substring(qIdx + 1).split('#').first);
        } catch (_) {}
      }
      return PlatformRbacHelper.canAccessRoute(
        norm,
        queryParams: qp,
        permissions: allowedKeys,
        denied: deniedKeys,
        isOwner: isSystemRoot,
      );
    }

    if (routes.contains(norm)) return true;

    final pathSegs = norm.split('/').where((s) => s.isNotEmpty).toList();
    for (final pattern in routes) {
      final pNorm = pattern.endsWith('/') && pattern.length > 1
          ? pattern.substring(0, pattern.length - 1)
          : pattern;
      if (pNorm == norm) return true;

      final pSegs = pNorm.split('/').where((s) => s.isNotEmpty).toList();
      // Exact length match with :param wildcards (e.g. /admin/exams/review/:id)
      if (pSegs.length == pathSegs.length) {
        bool segMatch = true;
        for (int i = 0; i < pSegs.length; i++) {
          if (pSegs[i].startsWith(':') || pSegs[i] == '*') continue;
          if (pSegs[i] != pathSegs[i]) {
            segMatch = false;
            break;
          }
        }
        if (segMatch) return true;
      }

      // Allow child sub-routes of non-parameterized module roots when not mapped separately
      if (pSegs.length >= 2 &&
          !pNorm.contains(':') &&
          norm.startsWith('$pNorm/')) {
        return true;
      }
    }

    // Aliases for legacy sub-routes mapped to parent module route
    if (norm == '/admin/stops' || norm == '/admin/trips-schedule') {
      return routes.contains('/admin/route-management');
    }
    if (norm == '/admin/students') {
      return routes.contains('/admin/users');
    }
    if (norm == '/student/alerts-notifications') {
      return routes.contains('/student/notifications') ||
          routes.contains('/student/alerts-notifications');
    }
    return false;
  }
}

class PermissionNotifier extends StateNotifier<PermissionState> {
  PermissionNotifier() : super(const PermissionState());

  Future<bool> loadFromCache({String? userId, String? instituteId}) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final uid = userId ?? _extractUserIdFromPrefs(prefs);
      final sid = instituteId ??
          prefs.getString('selected_institute_id') ??
          prefs.getString('institute_id') ??
          '';
      if (uid.isEmpty) return false;

      final cached = prefs.getString('rbac_perms_${uid}_$sid');
      if (cached == null || cached.isEmpty) return false;
      final decoded = jsonDecode(cached);
      if (decoded is Map<String, dynamic>) {
        state = PermissionState.fromJson(decoded, activeInstituteId: sid);
        return true;
      }
    } catch (e) {
      debugPrint('[PermissionNotifier] Cache load skipped: $e');
    }
    return false;
  }

  Future<void> fetchPermissions({String? instituteId, bool silent = false}) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final token = (prefs.getString('platform_auth_token') ?? prefs.getString('shamiit_master_token') ?? prefs.getString('auth_token'));
      if (token == null || token.isEmpty) return;

      final sid = instituteId ??
          prefs.getString('selected_institute_id') ??
          prefs.getString('institute_id') ??
          '';

      if (!silent) {
        state = state.copyWith(isLoading: true, error: null);
      }

      final uri = Uri.parse('${AppConfig.apiBaseUrl}/auth/my-permissions').replace(
        queryParameters: sid.isNotEmpty ? {'institute_id': sid} : null,
      );

      final response = await http
          .get(
            uri,
            headers: {
              'Content-Type': 'application/json',
              'Accept': 'application/json',
              'Authorization': 'Bearer $token',
              if (sid.isNotEmpty) 'X-Institute-Id': sid,
            },
          )
          .timeout(AppConfig.apiTimeout);

      if (response.statusCode == 200) {
        final body = jsonDecode(response.body);
        if (body is Map<String, dynamic> && body['success'] == true && body['data'] is Map<String, dynamic>) {
          final data = body['data'] as Map<String, dynamic>;
          state = PermissionState.fromJson(data, activeInstituteId: sid);
          final uid = _extractUserIdFromPrefs(prefs);
          if (uid.isNotEmpty) {
            await prefs.setString('rbac_perms_${uid}_$sid', jsonEncode(data));
          }
          return;
        }
      }
      state = state.copyWith(isLoading: false, error: 'Failed to load permissions (${response.statusCode})');
    } catch (e) {
      debugPrint('[PermissionNotifier] fetchPermissions error: $e');
      state = state.copyWith(isLoading: false, error: e.toString());
    }
  }

  void applyPlatformIdentity(Map<String, dynamic> user) {
    final eff = user['effective_rbac'];
    if (eff is Map<String, dynamic>) {
      state = PermissionState.fromJson(
        eff,
        activeInstituteId: (user['institute_id'] ?? '').toString(),
      );
      return;
    }
    if (eff is Map) {
      state = PermissionState.fromJson(
        Map<String, dynamic>.from(eff),
        activeInstituteId: (user['institute_id'] ?? '').toString(),
      );
      return;
    }
    final isRoot = user['is_platform_owner'] == true || user['is_company_owner'] == true;
    final merged = <String, dynamic>{
      'role_id': user['role_id'],
      'role_name': user['role_name'] ?? user['role'] ?? 'platform_staff',
      'role_code': user['platform_role_code'] ?? user['role_code'] ?? user['role'] ?? '',
      'display_name': user['role_name'] ?? 'Platform Staff',
      'is_system_root': isRoot,
      'allowed_keys': user['permissions'] ?? <dynamic>[],
      'denied_keys': user['denied_permissions'] ?? <dynamic>[],
      'screens': user['screens'] ?? <dynamic>[],
      'tabs': user['tabs'] ?? <dynamic>[],
      'features': user['features'] ?? <dynamic>[],
      'routes': user['routes'] ?? <dynamic>[],
      'crud': user['crud'] ?? <String, dynamic>{},
      'scopes_by_key': user['scopes_by_key'] ?? <String, dynamic>{},
    };
    state = PermissionState.fromJson(
      merged,
      activeInstituteId: (user['institute_id'] ?? '').toString(),
    );
  }

  void clear() {
    state = const PermissionState();
  }

  String _extractUserIdFromPrefs(SharedPreferences prefs) {
    try {
      final raw = prefs.getString('user_data');
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          return (decoded['id'] ?? '').toString();
        }
      }
    } catch (_) {}
    return '';
  }
}

final permissionProvider =
    StateNotifierProvider<PermissionNotifier, PermissionState>((ref) {
  return PermissionNotifier();
});
