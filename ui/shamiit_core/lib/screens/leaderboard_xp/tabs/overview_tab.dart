import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../constants/app_fonts.dart';
import '../providers/leaderboard_xp_provider.dart';
import '../widgets/xp_dialogs_and_drawers.dart';
import '../widgets/xp_theme_and_header.dart';

class OverviewTab extends ConsumerWidget {
  final bool canManage;
  final VoidCallback onChanged;

  const OverviewTab({super.key, required this.canManage, required this.onChanged});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = XpThemeColors.of(context);
    final state = ref.watch(leaderboardXpProvider);
    final notifier = ref.read(leaderboardXpProvider.notifier);
    final data = state.overviewData;
    final kpis = Map<String, dynamic>.from((data['kpis'] as Map?) ?? {});
    final rec = Map<String, dynamic>.from(((data['recipient_overview'] ?? data['recipient_breakdown']) as Map?) ?? {});
    final dist = Map<String, dynamic>.from((data['distributions'] as Map?) ?? {});
    final top = Map<String, dynamic>.from((data['top_performers'] as Map?) ?? {});
    final activeComps = (data['active_competitions'] as List?) ?? [];
    final recentGoals = (data['recent_goals'] as List?) ?? [];
    final recentTx = (data['recent_activity'] as List?) ?? [];

    final growthPct = kpis['xp_growth_pct'];
    final growthText = growthPct != null ? '${(growthPct as num) >= 0 ? '▲ +' : '▼ '}$growthPct% vs prior 30d' : null;
    final topCompany = (top['company_staff'] as List?) ?? (top['staff'] as List?) ?? [];
    final topPartners = (top['partner_teams'] as List?) ?? [];
    final topLeadership = (top['leadership'] as List?) ?? [];
    final leaderStaff = topCompany.isNotEmpty
        ? Map<String, dynamic>.from(topCompany.first as Map)
        : (topPartners.isNotEmpty ? Map<String, dynamic>.from(topPartners.first as Map) : null);

    final pad = MediaQuery.sizeOf(context).width < 680 ? 12.0 : 18.0;
    return SingleChildScrollView(
      padding: EdgeInsets.all(pad),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _GlobalFilterBar(state: state, notifier: notifier),
          const SizedBox(height: 14),

          // Top KPI Bento Strip (Compact 82px cards — never balloons on wide desktop)
          XpResponsiveKpiGrid(
            desktopCols: 5,
            tabletCols: 3,
            mobileCols: 2,
            cardHeight: 82,
            children: [
              XpRankSpotlightCard(
                badge: '#1 Top Performer',
                name: leaderStaff?['full_name']?.toString() ?? 'Top Earner',
                meta: leaderStaff?['department']?.toString() ?? leaderStaff?['designation']?.toString() ?? 'All Departments',
                xpText: '${formatXpNumber(leaderStaff?['total_xp'] as num?)} XP',
                onTap: () => notifier.setTab(1, recipientOverride: 'ALL'),
              ),
              XpKpiCard(
                label: 'Total XP Issued',
                value: formatXpNumber(kpis['total_xp_issued'] as num?),
                subText: growthText,
                icon: Icons.bolt_rounded,
                accentColor: XpPalette.primary,
                onTap: () => notifier.setTab(6),
              ),
              XpKpiCard(
                label: 'Active Participants',
                value: '${kpis['active_participants'] ?? 0} / ${kpis['total_participants'] ?? 0}',
                subText: '${kpis['participation_rate'] ?? 0}% active',
                icon: Icons.groups_rounded,
                accentColor: XpPalette.indigo,
                onTap: () => notifier.setTab(1, recipientOverride: 'ALL'),
              ),
              XpKpiCard(
                label: 'Total Competitions',
                value: '${kpis['total_competitions'] ?? 0}',
                subText: '${kpis['active_competitions'] ?? 0} Active',
                icon: Icons.emoji_events_rounded,
                accentColor: XpPalette.amber,
                onTap: () => notifier.setTab(2),
              ),
              XpKpiCard(
                label: 'Active Goals & OKRs',
                value: '${kpis['active_goals'] ?? 0}',
                subText: '${kpis['achieved_goals'] ?? 0} Completed',
                icon: Icons.track_changes_rounded,
                accentColor: XpPalette.emerald,
                onTap: () => notifier.setTab(3),
              ),
              XpKpiCard(
                label: 'Achievements Unlocked',
                value: '${kpis['achievements_unlocked'] ?? 0}',
                icon: Icons.verified_rounded,
                accentColor: XpPalette.purple,
                onTap: () => notifier.setTab(4),
              ),
              XpKpiCard(
                label: 'Rewards Issued',
                value: '${kpis['rewards_issued'] ?? 0}',
                icon: Icons.card_giftcard_rounded,
                accentColor: XpPalette.cyan,
                onTap: () => notifier.setTab(5),
              ),
              XpKpiCard(
                label: 'XP Redeemed',
                value: formatXpNumber(kpis['xp_redeemed'] as num?),
                icon: Icons.redeem_rounded,
                accentColor: XpPalette.rose,
                onTap: () => notifier.setTab(5),
              ),
              XpKpiCard(
                label: 'Engagement Score',
                value: '${kpis['avg_engagement_score'] ?? 0}%',
                icon: Icons.insights_rounded,
                accentColor: XpPalette.indigo,
              ),
              XpKpiCard(
                label: 'Avg Goal Progress',
                value: '${(kpis['avg_goal_progress'] as num?)?.round() ?? 0}%',
                subText: '${kpis['at_risk_goals'] ?? 0} At Risk',
                icon: Icons.trending_up_rounded,
                accentColor: XpPalette.amber,
                onTap: () => notifier.setTab(3),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // Corporate Workforce Breakdown 3-Panel Row (Company Staff, Partner Teams, Leadership)
          XpResponsiveKpiGrid(
            desktopCols: 3,
            tabletCols: 3,
            mobileCols: 1,
            cardHeight: 94,
            children: [
              _recipientPanel(c, 'Company Staff (SHAMIIT HQ)', Icons.apartment_rounded, XpPalette.primary, rec['company_staff'], () => notifier.setTab(1, recipientOverride: 'COMPANY_STAFF')),
              _recipientPanel(c, 'Partner Teams & Orgs', Icons.hub_rounded, XpPalette.purple, rec['partner_teams'], () => notifier.setTab(1, recipientOverride: 'PARTNER_TEAM')),
              _recipientPanel(c, 'Department Heads & Leads', Icons.military_tech_rounded, XpPalette.emerald, rec['leadership'], () => notifier.setTab(1, recipientOverride: 'LEADERSHIP')),
            ],
          ),
          const SizedBox(height: 14),

          // Main 2-Column Bento Workspace
          LayoutBuilder(
            builder: (context, constraints) {
              final wide = constraints.maxWidth >= 1020;
              final byCat = (dist['by_category'] as List?) ?? [];
              final monthly = (dist['monthly_growth'] as List?) ?? [];
              final byDept = (dist['by_department'] as List?) ?? [];
              final byRoleTier = (dist['by_role_tier'] as List?) ?? [];

              final leftCol = Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  LayoutBuilder(
                    builder: (ctxB, consB) {
                      final sideBySide = consB.maxWidth >= 620;
                      final deptCard = XpSectionCard(
                        title: 'XP by Department',
                        titleIcon: Icons.apartment_rounded,
                        child: _barBreakdown(c, byDept, 'department', 'total_xp', XpPalette.purple),
                      );
                      final roleCard = XpSectionCard(
                        title: 'XP by Role & Designation',
                        titleIcon: Icons.badge_rounded,
                        child: _barBreakdown(c, byRoleTier, 'role_name', 'total_xp', XpPalette.emerald),
                      );
                      if (!sideBySide) return Column(children: [deptCard, const SizedBox(height: 12), roleCard]);
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [Expanded(child: deptCard), const SizedBox(width: 14), Expanded(child: roleCard)],
                      );
                    },
                  ),
                  const SizedBox(height: 16),
                  XpSectionCard(
                    title: 'Active Competitions',
                    titleIcon: Icons.emoji_events_rounded,
                    trailing: TextButton(onPressed: () => notifier.setTab(2), child: const Text('View All →')),
                    child: activeComps.isEmpty
                        ? Padding(
                            padding: const EdgeInsets.symmetric(vertical: 16),
                            child: Center(child: Text('No active competitions right now.', style: TextStyle(fontSize: 12, color: c.textMuted))),
                          )
                        : Column(
                            children: activeComps.map((comp) {
                              final pct = (comp['completion_pct'] as num?)?.toDouble() ?? 0.0;
                              return ListTile(
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                leading: CircleAvatar(backgroundColor: c.paleSurface, child: Text(xpSafeEmoji(comp['icon']?.toString(), '🏆'))),
                                title: Text(comp['title']?.toString() ?? '', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: c.textPrimary)),
                                subtitle: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text('${comp['participants_count'] ?? 0} participants • Up to ${comp['max_xp'] ?? 0} XP', style: TextStyle(fontSize: 11, color: c.textSecondary)),
                                    const SizedBox(height: 4),
                                    XpProgressBar(pct: pct, height: 5),
                                  ],
                                ),
                                trailing: OutlinedButton(
                                  onPressed: () => showDialog(
                                    context: context,
                                    builder: (_) => CompetitionDetailDialog(competitionId: comp['id'].toString(), canManage: canManage, onChanged: onChanged),
                                  ),
                                  child: const Text('View', style: TextStyle(fontSize: 11)),
                                ),
                              );
                            }).toList(),
                          ),
                  ),
                  const SizedBox(height: 16),
                  // Top Performers Preview Strip (Company Staff, Partner Teams, Leadership)
                  LayoutBuilder(
                    builder: (ctx2, cons2) {
                      final cols2 = cons2.maxWidth >= 700 ? 2 : 1;
                      final cards = [
                        _topListCard(context, c, 'Top Company Staff', topCompany, 'COMPANY_STAFF', notifier),
                        _topListCard(context, c, 'Top Partner Leads', topPartners, 'PARTNER_TEAM', notifier),
                        _topListCard(context, c, 'Top Department Heads', topLeadership, 'LEADERSHIP', notifier),
                      ];
                      if (cols2 == 1) {
                        return Column(children: cards.map((x) => Padding(padding: const EdgeInsets.only(bottom: 12), child: x)).toList());
                      }
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: cards[0]), const SizedBox(width: 12), Expanded(child: cards[1])]),
                          const SizedBox(height: 12),
                          cards[2],
                        ],
                      );
                    },
                  ),
                ],
              );

              final rightCol = Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  XpSectionCard(
                    title: 'XP Breakdown by Category',
                    titleIcon: Icons.pie_chart_rounded,
                    child: XpDonutChart(
                      centerValue: formatXpNumber(kpis['total_xp_issued'] as num?),
                      centerLabel: 'Total XP',
                      slices: List.generate(byCat.length, (i) {
                        final row = byCat[i] as Map;
                        return (
                          label: state.options.labelFor('XP_ACTIVITY_CATEGORY', row['category']?.toString()),
                          value: (row['total_xp'] as num?)?.toDouble() ?? 0.0,
                          color: XpPalette.chartColors[i % XpPalette.chartColors.length],
                        );
                      }),
                    ),
                  ),
                  const SizedBox(height: 16),
                  XpSectionCard(
                    title: 'Monthly XP Growth',
                    titleIcon: Icons.show_chart_rounded,
                    child: XpTrendAreaChart(
                      color: XpPalette.primary,
                      points: monthly
                          .map((m) => (label: (m['month_label'] ?? '').toString(), value: (m['total_xp'] as num?)?.toDouble() ?? 0.0))
                          .toList(),
                    ),
                  ),
                  if (recentGoals.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    XpSectionCard(
                      title: 'Active OKRs & Goals',
                      titleIcon: Icons.track_changes_rounded,
                      trailing: TextButton(onPressed: () => notifier.setTab(3), child: const Text('View All →')),
                      child: Column(
                        children: recentGoals.map((g) {
                          final gp = (g['progress_pct'] as num?)?.toDouble() ?? 0.0;
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(child: Text(g['title']?.toString() ?? '', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: c.textPrimary), overflow: TextOverflow.ellipsis)),
                                    Text('${gp.round()}%', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: XpPalette.emerald)),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                XpProgressBar(pct: gp, color: XpPalette.emerald, height: 6),
                              ],
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  XpSectionCard(
                    title: 'Recent Auditable XP Activity',
                    titleIcon: Icons.history_rounded,
                    child: recentTx.isEmpty
                        ? Text('No recent XP activity recorded.', style: TextStyle(fontSize: 12, color: c.textMuted))
                        : Column(
                            children: recentTx.take(7).map((tx) {
                              final amt = (tx['amount'] as num?)?.toInt() ?? 0;
                              return InkWell(
                                onTap: () {
                                  final rid = tx['recipient_id']?.toString();
                                  if (rid != null && rid.isNotEmpty) {
                                    showDialog(
                                      context: context,
                                      builder: (_) => Align(
                                        alignment: Alignment.centerRight,
                                        child: Material(child: RecipientDetailDrawer(recipientId: rid, canManage: canManage, onChanged: onChanged)),
                                      ),
                                    );
                                  }
                                },
                                child: ListTile(
                                  dense: true,
                                  contentPadding: EdgeInsets.zero,
                                  leading: CircleAvatar(
                                    radius: 15,
                                    backgroundColor: (amt >= 0 ? XpPalette.emerald : XpPalette.rose).withValues(alpha: 0.16),
                                    child: Icon(amt >= 0 ? Icons.arrow_upward_rounded : Icons.undo_rounded,
                                        size: 15, color: amt >= 0 ? XpPalette.emerald : XpPalette.rose),
                                  ),
                                  title: Text(tx['recipient_name']?.toString() ?? '', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: c.textPrimary)),
                                  subtitle: Text(tx['description']?.toString() ?? '', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 10.5, color: c.textSecondary)),
                                  trailing: Text('${amt >= 0 ? '+' : ''}$amt XP',
                                      style: TextStyle(fontWeight: FontWeight.w800, fontSize: 11.5, color: amt >= 0 ? XpPalette.emerald : XpPalette.rose)),
                                ),
                              );
                            }).toList(),
                          ),
                  ),
                ],
              );

              if (!wide) {
                return Column(children: [leftCol, const SizedBox(height: 16), rightCol]);
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(flex: 2, child: leftCol),
                  const SizedBox(width: 16),
                  SizedBox(width: 360, child: rightCol),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _recipientPanel(XpThemeColors c, String title, IconData icon, Color color, dynamic raw, VoidCallback onTap) {
    final m = (raw as Map?) ?? {};
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
        decoration: BoxDecoration(
          color: c.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: c.blueBorder),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Icon(icon, color: color, size: 17),
                const SizedBox(width: 7),
                Expanded(child: Text(title, style: TextStyle(fontFamily: AppFonts.heading, fontSize: 12.5, fontWeight: FontWeight.w800, color: c.textPrimary), overflow: TextOverflow.ellipsis)),
                Icon(Icons.chevron_right_rounded, size: 17, color: c.textMuted),
              ],
            ),
            const SizedBox(height: 5),
            Text(formatXpNumber(m['total_xp'] as num?), style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: color, height: 1.1)),
            const SizedBox(height: 2),
            Text('${m['total_count'] ?? 0} participants • Avg ${formatXpNumber(m['avg_xp'] as num?)} XP',
                maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 10.5, color: c.textSecondary)),
          ],
        ),
      ),
    );
  }

  Widget _barBreakdown(XpThemeColors c, List<dynamic> rows, String labelKey, String valKey, Color color) {
    if (rows.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 20),
        child: Center(child: Text('No records match selected filters.', style: TextStyle(fontSize: 12, color: c.textMuted))),
      );
    }
    final maxVal = rows.map((r) => (r[valKey] as num?)?.toDouble() ?? 0.0).fold<double>(1, (a, b) => a > b ? a : b);
    return Column(
      children: rows.take(5).map((r) {
        final v = (r[valKey] as num?)?.toDouble() ?? 0.0;
        final pct = maxVal > 0 ? (v / maxVal) * 100.0 : 0.0;
        return Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(child: Text(r[labelKey]?.toString() ?? '', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: c.textPrimary), overflow: TextOverflow.ellipsis)),
                  Text('${formatXpNumber(v)} XP', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: c.textSecondary)),
                ],
              ),
              const SizedBox(height: 4),
              XpProgressBar(pct: pct, color: color, height: 6),
            ],
          ),
        );
      }).toList(),
    );
  }

  Widget _topListCard(BuildContext context, XpThemeColors c, String title, List<dynamic> items, String recipientType, LeaderboardXpNotifier notifier) {
    return XpSectionCard(
      title: title,
      trailing: TextButton(onPressed: () => notifier.setTab(1, recipientOverride: recipientType), child: const Text('View All →', style: TextStyle(fontSize: 11))),
      child: items.isEmpty
          ? Text('No ranked records yet.', style: TextStyle(fontSize: 12, color: c.textMuted))
          : Column(
              children: items.asMap().entries.map((entry) {
                final idx = entry.key;
                final r = entry.value as Map;
                final medal = idx == 0 ? '🥇' : (idx == 1 ? '🥈' : (idx == 2 ? '🥉' : '#${idx + 1}'));
                return ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Text(medal, style: const TextStyle(fontSize: 16)),
                  title: Text(r['full_name']?.toString() ?? '', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: c.textPrimary), overflow: TextOverflow.ellipsis),
                  subtitle: Text(r['class']?.toString() ?? r['department']?.toString() ?? r['level_name']?.toString() ?? '', style: TextStyle(fontSize: 10, color: c.textSecondary)),
                  trailing: Text('${formatXpNumber(r['total_xp'] as num?)} XP', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: XpPalette.primary)),
                  onTap: () => showDialog(
                    context: context,
                    builder: (_) => Align(
                      alignment: Alignment.centerRight,
                      child: Material(child: RecipientDetailDrawer(recipientId: r['id'].toString(), canManage: canManage, onChanged: onChanged)),
                    ),
                  ),
                );
              }).toList(),
            ),
    );
  }

}

class _GlobalFilterBar extends StatelessWidget {
  final LeaderboardXpState state;
  final LeaderboardXpNotifier notifier;

  const _GlobalFilterBar({required this.state, required this.notifier});

  @override
  Widget build(BuildContext context) {
    final c = XpThemeColors.of(context);
    final cats = state.options.lookup('XP_ACTIVITY_CATEGORY');
    final recTypes = state.options.lookup('RECIPIENT_TYPE').where((r) => r.code.toUpperCase() != 'INSTITUTION').toList();

    return XpSectionCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Wrap(
        spacing: 10,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.filter_alt_outlined, size: 17, color: XpPalette.primary),
              const SizedBox(width: 6),
              Text('Global Filters:', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: c.textPrimary)),
            ],
          ),
          XpFilterDropdown<String>(
            label: 'Workforce Scope',
            icon: Icons.people_outline_rounded,
            value: state.recipientSubTab,
            items: [
              if (!recTypes.any((r) => r.code == 'ALL'))
                const DropdownMenuItem(value: 'ALL', child: Text('All Workforce & Partners')),
              if (!recTypes.any((r) => r.code == 'COMPANY_STAFF'))
                const DropdownMenuItem(value: 'COMPANY_STAFF', child: Text('Company Staff (HQ)')),
              if (!recTypes.any((r) => r.code == 'PARTNER_TEAM'))
                const DropdownMenuItem(value: 'PARTNER_TEAM', child: Text('Partner Organizations')),
              ...recTypes.map((r) => DropdownMenuItem(value: r.code, child: Text(r.label))),
            ],
            onChanged: (v) => notifier.setRecipientSubTab(v ?? 'ALL'),
          ),
          if (cats.isNotEmpty)
            XpFilterDropdown<String>(
              label: 'XP Category',
              icon: Icons.category_outlined,
              value: state.categoryCode,
              items: [
                const DropdownMenuItem(value: null, child: Text('All Categories')),
                ...cats.map((ct) => DropdownMenuItem(value: ct.code, child: Text(ct.label))),
              ],
              onChanged: (v) => notifier.updateFilters(categoryCode: v, clearCategory: v == null),
            ),
          XpClearFiltersButton(
            hasActiveFilters: state.hasActiveFilters,
            onPressed: () => notifier.resetFilters(),
          ),
        ],
      ),
    );
  }
}
