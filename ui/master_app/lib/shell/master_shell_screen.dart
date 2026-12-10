import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shamiit_core/shamiit_core.dart';

class _NavItem {
  final String label;
  final String route;
  final IconData icon;
  final String section;
  final String? permission;
  final String keywords;
  const _NavItem({
    required this.label,
    required this.route,
    required this.icon,
    required this.section,
    this.permission,
    this.keywords = '',
  });
}

const List<_NavItem> _navItems = [
  // 1. COMMAND CENTER
  _NavItem(label: 'Master Dashboard', route: '/console/dashboard', icon: Icons.space_dashboard_rounded, section: 'COMMAND CENTER', keywords: 'overview kpi revenue growth'),
  _NavItem(label: 'AI Executive Copilot', route: '/console/ai-chat', icon: Icons.smart_toy_rounded, section: 'COMMAND CENTER', keywords: 'assistant prompt insights sse'),
  _NavItem(label: 'Work Management', route: '/console/work', icon: Icons.view_kanban_rounded, section: 'COMMAND CENTER', keywords: 'sprint kanban board tasks'),
  _NavItem(label: 'Company Calendar', route: '/console/calendar', icon: Icons.calendar_month_rounded, section: 'COMMAND CENTER', keywords: 'schedule qbr events'),
  _NavItem(label: 'Team Messages', route: '/console/messages', icon: Icons.forum_rounded, section: 'COMMAND CENTER', keywords: 'chat channels websocket'),
  _NavItem(label: 'Team Leaderboard', route: '/console/leaderboard', icon: Icons.emoji_events_rounded, section: 'COMMAND CENTER', keywords: 'xp badges ranking'),

  // 2. PARTNERS & REVENUE
  _NavItem(label: 'Partners Directory', route: '/console/partners', icon: Icons.apartment_rounded, section: 'PARTNERS & REVENUE', permission: 'master.partners.read', keywords: 'partners quotas api keys'),
  _NavItem(label: 'Custom Domains', route: '/console/domains', icon: Icons.language_rounded, section: 'PARTNERS & REVENUE', permission: 'master.domains.manage', keywords: 'dns cname tls verify'),
  _NavItem(label: 'Subscriptions & Billing', route: '/console/billing', icon: Icons.workspace_premium_rounded, section: 'PARTNERS & REVENUE', permission: 'master.billing.read', keywords: 'plans gst invoices revenue'),
  _NavItem(label: 'SaaS & Partner Analytics', route: '/console/analytics', icon: Icons.trending_up_rounded, section: 'PARTNERS & REVENUE', permission: 'master.dashboard.read', keywords: 'mrr waterfall cohorts adoption'),

  // 3. SUPPORT & COMMS
  _NavItem(label: 'Support Sessions', route: '/console/support-sessions', icon: Icons.admin_panel_settings_rounded, section: 'SUPPORT & COMMS', permission: 'master.partners.read', keywords: 'impersonation support audit'),
  _NavItem(label: 'IT Support Helpdesk', route: '/console/tickets', icon: Icons.confirmation_number_rounded, section: 'SUPPORT & COMMS', keywords: 'tickets escalations sla'),
  _NavItem(label: 'Website Inquiries', route: '/console/contact-queries', icon: Icons.contact_mail_rounded, section: 'SUPPORT & COMMS', keywords: 'leads contact form'),
  _NavItem(label: 'Announcements', route: '/console/announcements', icon: Icons.campaign_rounded, section: 'SUPPORT & COMMS', keywords: 'bulletins releases'),
  _NavItem(label: 'Alerts & Notifications', route: '/console/notifications', icon: Icons.notifications_active_rounded, section: 'SUPPORT & COMMS', keywords: 'alerts feed'),

  // 4. GOVERNANCE & HR
  _NavItem(label: 'Company Team', route: '/console/users', icon: Icons.badge_rounded, section: 'GOVERNANCE & HR', keywords: 'staff operators accounts'),
  _NavItem(label: 'Roles & Permissions', route: '/console/roles', icon: Icons.verified_user_rounded, section: 'GOVERNANCE & HR', permission: 'master.roles.manage', keywords: 'rbac matrix permissions'),
  _NavItem(label: 'Company HR Suite', route: '/console/hr', icon: Icons.groups_rounded, section: 'GOVERNANCE & HR', permission: 'master.hr.manage', keywords: 'employees jobs policies'),
  _NavItem(label: 'Legal & Compliance', route: '/console/compliance', icon: Icons.gavel_rounded, section: 'GOVERNANCE & HR', permission: 'master.partners.read', keywords: 'dpdp agreements sla policies'),
  _NavItem(label: 'Audit Logs', route: '/console/audit-logs', icon: Icons.policy_rounded, section: 'GOVERNANCE & HR', keywords: 'security trail'),

  // 5. INFRASTRUCTURE & SYSTEM
  _NavItem(label: 'Infra & Supabase Monitor', route: '/console/infra', icon: Icons.monitor_heart_rounded, section: 'INFRA & SYSTEM', permission: 'master.infra.read', keywords: 'supabase gotrue storage postgres redis cpu'),
  _NavItem(label: 'API Gateway & Logs', route: '/console/api-gateway', icon: Icons.hub_rounded, section: 'INFRA & SYSTEM', permission: 'master.infra.read', keywords: 'requests telemetry partner keys'),
  _NavItem(label: 'Vault Secrets', route: '/console/vault', icon: Icons.vpn_key_rounded, section: 'INFRA & SYSTEM', permission: 'master.vault.manage', keywords: 'pgcrypto keys secrets'),
  _NavItem(label: 'Data & Backups', route: '/console/backups', icon: Icons.backup_table_rounded, section: 'INFRA & SYSTEM', permission: 'master.infra.read', keywords: 'tables database snapshot export'),
  _NavItem(label: 'Lookup Management', route: '/console/lookups', icon: Icons.tune_rounded, section: 'INFRA & SYSTEM', keywords: 'codes taxonomy'),
  _NavItem(label: 'System Config', route: '/console/config', icon: Icons.settings_suggest_rounded, section: 'INFRA & SYSTEM', permission: 'master.config.manage', keywords: 'global branding mfa'),
];

class MasterShellScreen extends ConsumerStatefulWidget {
  final Widget child;
  const MasterShellScreen({super.key, required this.child});

  @override
  ConsumerState<MasterShellScreen> createState() => _MasterShellScreenState();
}

class _MasterShellScreenState extends ConsumerState<MasterShellScreen> {
  final _searchCtrl = TextEditingController();
  bool _collapsed = false;
  bool _allExpanded = false;
  String _search = '';
  final Set<String> _collapsedSections = {};

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  List<_NavItem> _visibleItems(MasterAuthState auth) {
    return _navItems.where((it) {
      if (it.permission != null && !auth.hasPermission(it.permission!)) return false;
      if (_search.isNotEmpty) {
        final q = _search.toLowerCase();
        return it.label.toLowerCase().contains(q) ||
            it.section.toLowerCase().contains(q) ||
            it.keywords.toLowerCase().contains(q);
      }
      return true;
    }).toList();
  }

  _NavItem _activeBreadcrumb(String path) {
    for (final it in _navItems) {
      if (path == it.route || path.startsWith('${it.route}/')) return it;
    }
    if (path.startsWith('/console/profile')) {
      return const _NavItem(label: 'My Profile & 2FA', route: '/console/profile', icon: Icons.manage_accounts_rounded, section: 'ACCOUNT');
    }
    return _navItems.first;
  }

  Future<void> _openQuickCommandPalette() async {
    final auth = ref.read(masterAuthProvider);
    final items = _navItems.where((it) => it.permission == null || auth.hasPermission(it.permission!)).toList();
    String query = '';

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final matches = items.where((it) {
            if (query.isEmpty) return true;
            final q = query.toLowerCase();
            return it.label.toLowerCase().contains(q) || it.section.toLowerCase().contains(q) || it.keywords.toLowerCase().contains(q);
          }).toList();
          return AlertDialog(
            titlePadding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
            contentPadding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
            title: TextField(
              autofocus: true,
              onChanged: (v) => setModalState(() => query = v.trim()),
              decoration: const InputDecoration(
                hintText: 'Jump to any Master module...',
                prefixIcon: Icon(Icons.search_rounded),
              ),
            ),
            content: SizedBox(
              width: 480,
              height: 360,
              child: ListView.builder(
                itemCount: matches.length,
                itemBuilder: (_, i) {
                  final it = matches[i];
                  return ListTile(
                    dense: true,
                    leading: Icon(it.icon, size: 18),
                    title: Text(it.label, style: const TextStyle(fontWeight: FontWeight.w600)),
                    subtitle: Text(it.section, style: const TextStyle(fontSize: 10.5)),
                    onTap: () {
                      Navigator.of(ctx).pop();
                      context.go(it.route);
                    },
                  );
                },
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildSidebar(BuildContext context, {required bool isDrawer}) {
    final auth = ref.watch(masterAuthProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primary = Theme.of(context).colorScheme.primary;
    final currentPath = GoRouterState.of(context).uri.path;
    final borderColor = isDark ? const Color(0xFF1E293B) : const Color(0xFFE2E8F0);

    final filtered = _visibleItems(auth);
    final sections = <String>[];
    for (final it in filtered) {
      if (!sections.contains(it.section)) sections.add(it.section);
    }
    final effCollapsed = !isDrawer && _collapsed;

    return Container(
      width: effCollapsed ? 74 : 262,
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        border: Border(right: BorderSide(color: borderColor)),
      ),
      child: SafeArea(
        child: Column(
          children: [
            // Brand Header matching EduSHAMIIT Cloud
            Padding(
              padding: EdgeInsets.fromLTRB(effCollapsed ? 12 : 16, 14, effCollapsed ? 12 : 12, 10),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [primary, Color.lerp(primary, const Color(0xFF06B6D4), 0.35)!],
                      ),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(Icons.hub_rounded, color: Colors.white, size: 18),
                  ),
                  if (!effCollapsed) ...[
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('SHAMIIT Cloud', style: GoogleFonts.outfit(fontSize: 15, fontWeight: FontWeight.w800)),
                          Text('Master Owner Plane', style: GoogleFonts.dmSans(fontSize: 10.5, color: primary, fontWeight: FontWeight.w600)),
                        ],
                      ),
                    ),
                    if (!isDrawer)
                      IconButton(
                        tooltip: 'Collapse Sidebar',
                        icon: const Icon(Icons.chevron_left_rounded, size: 20),
                        onPressed: () => setState(() => _collapsed = true),
                      ),
                  ],
                ],
              ),
            ),
            if (effCollapsed && !isDrawer)
              IconButton(
                tooltip: 'Expand Sidebar',
                icon: const Icon(Icons.chevron_right_rounded, size: 20),
                onPressed: () => setState(() => _collapsed = false),
              ),

            if (!effCollapsed) ...[
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                child: TextField(
                  controller: _searchCtrl,
                  onChanged: (v) => setState(() => _search = v.trim()),
                  style: const TextStyle(fontSize: 12.5),
                  decoration: InputDecoration(
                    hintText: 'Search modules... (Ctrl+K)',
                    prefixIcon: const Icon(Icons.search_rounded, size: 17),
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(vertical: 8, horizontal: 10),
                    suffixIcon: _search.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.clear_rounded, size: 15),
                            onPressed: () {
                              _searchCtrl.clear();
                              setState(() => _search = '');
                            },
                          )
                        : null,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('${filtered.length} modules', style: GoogleFonts.dmSans(fontSize: 10.5, color: const Color(0xFF64748B))),
                    InkWell(
                      onTap: () {
                        setState(() {
                          _allExpanded = !_allExpanded;
                          if (_allExpanded) {
                            _collapsedSections.clear();
                          } else {
                            _collapsedSections.clear();
                          }
                        });
                      },
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(_collapsedSections.isEmpty ? Icons.unfold_less_rounded : Icons.unfold_more_rounded, size: 14, color: primary),
                          const SizedBox(width: 4),
                          Text('Groups', style: GoogleFonts.dmSans(fontSize: 11, fontWeight: FontWeight.w600, color: primary)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],

            Expanded(
              child: ListView(
                padding: EdgeInsets.symmetric(horizontal: effCollapsed ? 8 : 10, vertical: 4),
                children: [
                  for (final sec in sections) ...[
                    if (!effCollapsed)
                      InkWell(
                        onTap: () {
                          setState(() {
                            if (_collapsedSections.contains(sec)) {
                              _collapsedSections.remove(sec);
                            } else {
                              _collapsedSections.add(sec);
                            }
                          });
                        },
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(8, 12, 8, 4),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  sec,
                                  style: GoogleFonts.dmSans(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 1.0,
                                    color: isDark ? const Color(0xFF64748B) : const Color(0xFF94A3B8),
                                  ),
                                ),
                              ),
                              Icon(
                                _collapsedSections.contains(sec) ? Icons.keyboard_arrow_right_rounded : Icons.keyboard_arrow_down_rounded,
                                size: 15,
                                color: const Color(0xFF94A3B8),
                              ),
                            ],
                          ),
                        ),
                      ),
                    if (!_collapsedSections.contains(sec) || _search.isNotEmpty || effCollapsed)
                      for (final item in filtered.where((e) => e.section == sec))
                        Builder(builder: (_) {
                          final active = currentPath == item.route || currentPath.startsWith('${item.route}/');
                          if (effCollapsed) {
                            return Tooltip(
                              message: item.label,
                              child: InkWell(
                                borderRadius: BorderRadius.circular(10),
                                onTap: () => context.go(item.route),
                                child: Container(
                                  margin: const EdgeInsets.only(bottom: 4),
                                  padding: const EdgeInsets.all(10),
                                  decoration: BoxDecoration(
                                    color: active ? primary.withValues(alpha: 0.14) : Colors.transparent,
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Icon(item.icon, size: 19, color: active ? primary : null),
                                ),
                              ),
                            );
                          }
                          return ListTile(
                            dense: true,
                            visualDensity: const VisualDensity(vertical: -1),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                            selected: active,
                            selectedTileColor: primary.withValues(alpha: 0.12),
                            leading: Icon(item.icon, size: 18, color: active ? primary : null),
                            title: Text(
                              item.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.dmSans(
                                fontSize: 12.8,
                                fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                                color: active ? primary : null,
                              ),
                            ),
                            onTap: () {
                              if (isDrawer) Navigator.of(context).pop();
                              context.go(item.route);
                            },
                          );
                        }),
                  ],
                ],
              ),
            ),

            Container(
              decoration: BoxDecoration(border: Border(top: BorderSide(color: borderColor))),
              child: effCollapsed
                  ? Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: IconButton(
                        tooltip: 'Sign Out',
                        icon: const Icon(Icons.logout_rounded, size: 19),
                        onPressed: () async {
                          await ref.read(masterAuthProvider.notifier).logout();
                          if (context.mounted) context.go('/login');
                        },
                      ),
                    )
                  : ListTile(
                      dense: true,
                      leading: CircleAvatar(
                        radius: 15,
                        backgroundColor: primary.withValues(alpha: 0.16),
                        child: Text(auth.fullName.isNotEmpty ? auth.fullName[0].toUpperCase() : 'S',
                            style: TextStyle(color: primary, fontWeight: FontWeight.w700)),
                      ),
                      title: Text(auth.fullName, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700), overflow: TextOverflow.ellipsis),
                      subtitle: Text(auth.isCompanyOwner ? 'Company Owner' : auth.designation,
                          style: const TextStyle(fontSize: 10.5), overflow: TextOverflow.ellipsis),
                      trailing: IconButton(
                        tooltip: 'Sign Out',
                        icon: const Icon(Icons.logout_rounded, size: 18),
                        onPressed: () async {
                          await ref.read(masterAuthProvider.notifier).logout();
                          if (context.mounted) context.go('/login');
                        },
                      ),
                      onTap: () => context.go('/console/profile'),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDesktop = MediaQuery.sizeOf(context).width >= 1024;
    final auth = ref.watch(masterAuthProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primary = Theme.of(context).colorScheme.primary;
    final currentPath = GoRouterState.of(context).uri.path;
    final activeItem = _activeBreadcrumb(currentPath);

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyK, control: true): _openQuickCommandPalette,
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          drawer: isDesktop ? null : Drawer(child: _buildSidebar(context, isDrawer: true)),
          body: Row(
            children: [
              if (isDesktop) _buildSidebar(context, isDrawer: false),
              Expanded(
                child: Column(
                  children: [
                    // Sleek EduSHAMIIT-style Top Chrome
                    Container(
                      height: 58,
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      decoration: BoxDecoration(
                        color: Theme.of(context).cardColor,
                        border: Border(
                          bottom: BorderSide(color: isDark ? const Color(0xFF1E293B) : const Color(0xFFE2E8F0)),
                        ),
                      ),
                      child: Row(
                        children: [
                          if (!isDesktop)
                            Builder(
                              builder: (ctx) => IconButton(
                                icon: const Icon(Icons.menu_rounded),
                                onPressed: () => Scaffold.of(ctx).openDrawer(),
                              ),
                            ),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                            decoration: BoxDecoration(
                              color: primary.withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(9),
                              border: Border.all(color: primary.withValues(alpha: 0.28)),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(activeItem.icon, size: 15, color: primary),
                                const SizedBox(width: 7),
                                Text(
                                  activeItem.label,
                                  style: GoogleFonts.dmSans(fontSize: 12.5, fontWeight: FontWeight.w700, color: primary),
                                ),
                              ],
                            ),
                          ),
                          const Spacer(),
                          IconButton(
                            tooltip: 'Public Company Website',
                            icon: const Icon(Icons.public_rounded, size: 19),
                            onPressed: () => context.go('/'),
                          ),
                          IconButton(
                            tooltip: 'AI Executive Copilot',
                            icon: const Icon(Icons.smart_toy_outlined, size: 19),
                            onPressed: () => context.go('/console/ai-chat'),
                          ),
                          IconButton(
                            tooltip: 'Team Messages',
                            icon: const Icon(Icons.chat_bubble_outline_rounded, size: 19),
                            onPressed: () => context.go('/console/messages'),
                          ),
                          IconButton(
                            tooltip: 'System Alerts',
                            icon: const Icon(Icons.notifications_none_rounded, size: 20),
                            onPressed: () => context.go('/console/notifications'),
                          ),
                          IconButton(
                            tooltip: 'Toggle Light/Dark',
                            icon: Icon(isDark ? Icons.light_mode_rounded : Icons.dark_mode_rounded, size: 19),
                            onPressed: () {
                              ref.read(masterAppearanceProvider.notifier).setAppearance(theme: isDark ? 'Light' : 'Dark');
                            },
                          ),
                          const SizedBox(width: 6),
                          InkWell(
                            onTap: () => context.go('/console/profile'),
                            borderRadius: BorderRadius.circular(24),
                            child: Container(
                              padding: const EdgeInsets.fromLTRB(6, 4, 10, 4),
                              decoration: BoxDecoration(
                                color: primary.withValues(alpha: 0.08),
                                borderRadius: BorderRadius.circular(24),
                                border: Border.all(color: primary.withValues(alpha: 0.25)),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  CircleAvatar(
                                    radius: 13,
                                    backgroundColor: primary,
                                    child: Text(
                                      auth.fullName.isNotEmpty ? auth.fullName[0].toUpperCase() : 'O',
                                      style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700),
                                    ),
                                  ),
                                  if (isDesktop) ...[
                                    const SizedBox(width: 8),
                                    Text(auth.fullName, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                                    const SizedBox(width: 6),
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                      decoration: BoxDecoration(color: primary.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(10)),
                                      child: Text(
                                        auth.isCompanyOwner ? 'Company Owner' : 'Team',
                                        style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: primary),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Expanded(child: widget.child),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
