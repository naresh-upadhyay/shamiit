import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shamiit_core/shamiit_core.dart';

import '../platform_providers.dart';


class PlatformDashboardScreen extends ConsumerStatefulWidget {
  const PlatformDashboardScreen({super.key});

  @override
  ConsumerState<PlatformDashboardScreen> createState() => _PlatformDashboardScreenState();
}

class _PlatformDashboardScreenState extends ConsumerState<PlatformDashboardScreen> {
  bool _loading = true;
  String? _error;
  Map<String, dynamic> _data = {};
  int _days = 30;
  String _sortBy = 'institutes_managed';
  String _sortOrder = 'DESC';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _bulkDashboardPartnerAction(
    List<Map<String, dynamic>> selected,
    String action,
  ) async {
    if (selected.isEmpty) return;
    final ok = await showPlatformConfirmDialog(
      context,
      title: '${action == 'activate' ? 'Activate' : 'Suspend'} ${selected.length} Partner(s)?',
      message: 'Update partner portal status for the selected organizations.',
      confirmLabel: action == 'activate' ? 'Activate Selected' : 'Suspend Selected',
      confirmColor: action == 'activate' ? const Color(0xFF10B981) : const Color(0xFFEF4444),
    );
    if (!ok) return;
    try {
      await ApiService().post('/platform/partners/bulk-status', {
        'institute_ids': selected.map((e) => e['id']).toList(),
        'action': action,
        'reason': 'Bulk $action from Executive Dashboard',
      });
      if (mounted) showPlatformToast(context, 'Updated ${selected.length} partner(s).');
      _load();
    } catch (e) {
      if (mounted) showPlatformToast(context, e.toString(), isError: true);
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await ApiService().get(
        '/platform/dashboard',
        query: {'days': _days, 'sort_by': _sortBy, 'sort_order': _sortOrder},
        useCache: false,
      );
      if (res['success'] == true && res['data'] is Map) {
        setState(() {
          _data = Map<String, dynamic>.from(res['data'] as Map);
          _loading = false;
        });
      } else {
        setState(() {
          _error = (res['detail'] ?? 'Failed to load platform dashboard').toString();
          _loading = false;
        });
      }
    } catch (e) {
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final kpis = Map<String, dynamic>.from(_data['kpis'] as Map? ?? {});
    final companyOps = Map<String, dynamic>.from(_data['company_ops'] as Map? ?? {});
    final growthChart = (_data['growth_chart'] as List<dynamic>? ?? []).whereType<Map>().toList();
    final revenueChart = (_data['revenue_chart'] as List<dynamic>? ?? []).whereType<Map>().toList();
    final subBreakdown = (_data['subscription_breakdown'] as List<dynamic>? ?? []).whereType<Map>().toList();
    final instituteComparison = (_data['partner_comparison'] as List<dynamic>? ?? _data['institute_comparison'] as List<dynamic>? ?? []).whereType<Map>().toList();
    final recentRegs = (_data['recent_registrations'] as List<dynamic>? ?? []).whereType<Map>().toList();
    final recentActivity = (_data['recent_activity'] as List<dynamic>? ?? []).whereType<Map>().toList();
    final health = (_data['system_health'] as List<dynamic>? ?? []).whereType<Map>().toList();

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PlatformPageHeader(
            eyebrow: 'SHAMIIT CORPORATE HQ',
            title: 'Company Executive Command Center',
            subtitle: 'Manage Shami Innovation & Technologies LLP operations — CRM, HR, Sprints, Infrastructure — alongside the EduSHAMIIT B2B Partner Network.',
            icon: Icons.space_dashboard_rounded,
            isLoading: _loading,
            onRefresh: _load,
            actions: [
              SizedBox(
                width: 170,
                child: AppSearchableDropdown<int>(
                  value: _days,
                  items: const [7, 30, 90, 365],
                  itemLabel: (d) => d == 365 ? 'Last 12 Months' : 'Last $d Days',
                  onChanged: (v) {
                    if (v != null) {
                      setState(() => _days = v);
                      _load();
                    }
                  },
                ),
              ),
              PlatformPageHeader.primaryButton(
                onPressed: () => context.go('/platform/institutes/register'),
                icon: Icons.add_business_rounded,
                label: 'Onboard Partner',
              ),
              PlatformPageHeader.secondaryButton(
                context: context,
                onPressed: () => context.go('/platform/domains'),
                icon: Icons.language_rounded,
                label: 'Partner Domains',
              ),
            ],
          ),
          const SizedBox(height: 18),
          if (_loading && _data.isEmpty)
            const Center(child: Padding(padding: EdgeInsets.all(48), child: CircularProgressIndicator()))
          else if (_error != null && _data.isEmpty)
            PlatformErrorState(message: _error!, onRetry: _load)
          else ...[
            // Primary Company & Partner Ecosystem KPI Grid
            LayoutBuilder(builder: (ctx, c) {
              final cols = c.maxWidth >= 1200 ? 4 : (c.maxWidth >= 700 ? 2 : 1);
              final w = (c.maxWidth - (cols - 1) * 14) / cols;
              final cards = [
                PlatformKpiCard(
                  label: 'Partner Organizations',
                  value: '${kpis['total_partners'] ?? kpis['total_institutes'] ?? 0}',
                  sublabel: '${kpis['active_partners'] ?? kpis['active_institutes'] ?? 0} active • ${kpis['trial_partners'] ?? kpis['trial_institutes'] ?? 0} trial • ${kpis['verified_domains_count'] ?? 0} verified domains',
                  icon: Icons.apartment_rounded,
                  color: Theme.of(context).colorScheme.primary,
                ),
                PlatformKpiCard(
                  label: 'Partner Recurring Revenue',
                  value: formatInr(kpis['mrr'] as num?),
                  sublabel: 'ARR: ${formatInr(kpis['arr'] as num?)} • ${kpis['active_subscriptions'] ?? 0} active licenses',
                  icon: Icons.currency_rupee_rounded,
                  color: const Color(0xFF10B981),
                ),
                PlatformKpiCard(
                  label: 'Partner Institute Footprint',
                  value: '${kpis['total_institutes_managed'] ?? 0} / ${kpis['total_institutes_quota'] ?? 0} Institutes',
                  sublabel: '${kpis['total_students_managed'] ?? kpis['total_students'] ?? 0} students • ${kpis['avg_partner_health'] ?? 100}% avg partner health',
                  icon: Icons.hub_rounded,
                  color: const Color(0xFF06B6D4),
                ),
                PlatformKpiCard(
                  label: 'CRM Inquiries & Live Chat',
                  value: '${companyOps['website_inquiries_open'] ?? 0} Open Leads',
                  sublabel: '${companyOps['website_inquiries_total'] ?? 0} inquiries • ${companyOps['live_chats_active'] ?? 0} active visitor chats',
                  icon: Icons.contact_mail_rounded,
                  color: const Color(0xFFF59E0B),
                ),
                PlatformKpiCard(
                  label: 'Work Sprints & Delivery',
                  value: '${companyOps['work_items_open'] ?? 0} Open Tasks',
                  sublabel: '${companyOps['work_items_done'] ?? 0} shipped • ${companyOps['active_sprints_count'] ?? 0} active sprints',
                  icon: Icons.view_kanban_rounded,
                  color: const Color(0xFF8B5CF6),
                ),
                PlatformKpiCard(
                  label: 'Company Team & Hiring',
                  value: '${companyOps['team_users_count'] ?? 0} Staff Accounts',
                  sublabel: '${companyOps['hr_employees_count'] ?? 0} HR profiles • ${companyOps['open_jobs_count'] ?? 0} open job roles',
                  icon: Icons.groups_rounded,
                  color: const Color(0xFF3B82F6),
                ),
                PlatformKpiCard(
                  label: 'Infra & API Gateway ($_days d)',
                  value: '${kpis['api_calls_period'] ?? 0} Requests',
                  sublabel: '${companyOps['active_api_routes_count'] ?? 0} routes • ${companyOps['vault_secrets_count'] ?? 0} vault secrets',
                  icon: Icons.dns_rounded,
                  color: const Color(0xFFEC4899),
                ),
                PlatformKpiCard(
                  label: 'Partner SLA & Support',
                  value: '${kpis['open_tickets'] ?? 0} Escalations',
                  sublabel: '${kpis['active_support_sessions'] ?? 0} support sessions • ${kpis['pending_payments_count'] ?? 0} open invoices',
                  icon: Icons.support_agent_rounded,
                  color: const Color(0xFF14B8A6),
                ),
              ];
              return Wrap(
                spacing: 14,
                runSpacing: 14,
                children: cards.map((card) => SizedBox(width: w, child: card)).toList(),
              );
            }),
            const SizedBox(height: 16),
            // Quick Company Command Center Links
            Wrap(
              spacing: 10,
              runSpacing: 8,
              children: [
                ActionChip(
                  avatar: const Icon(Icons.contact_mail_outlined, size: 16),
                  label: Text('Website Leads (${companyOps['website_inquiries_open'] ?? 0})'),
                  onPressed: () => context.go('/platform/contact-queries'),
                ),
                ActionChip(
                  avatar: const Icon(Icons.view_kanban_outlined, size: 16),
                  label: Text('Sprint Board (${companyOps['work_items_open'] ?? 0})'),
                  onPressed: () => context.go('/platform/work/board'),
                ),
                ActionChip(
                  avatar: const Icon(Icons.groups_outlined, size: 16),
                  label: Text('HR & Recruitment (${companyOps['hr_employees_count'] ?? 0})'),
                  onPressed: () => context.go('/platform/hr/overview'),
                ),
                ActionChip(
                  avatar: const Icon(Icons.language_outlined, size: 16),
                  label: Text('Partner Custom Domains (${kpis['verified_domains_count'] ?? 0} active)'),
                  onPressed: () => context.go('/platform/domains'),
                ),
                ActionChip(
                  avatar: const Icon(Icons.dns_outlined, size: 16),
                  label: const Text('Infra & Containers'),
                  onPressed: () => context.go('/platform/infra'),
                ),
                ActionChip(
                  avatar: const Icon(Icons.smart_toy_outlined, size: 16),
                  label: const Text('AI Copilot'),
                  onPressed: () => context.go('/platform/ai-chat'),
                ),
              ],
            ),
            const SizedBox(height: 18),

            // Charts Row: Partner & Managed Institute Growth & Revenue Trend
            LayoutBuilder(builder: (ctx, c) {
              final twoCol = c.maxWidth >= 980;
              final child1 = PlatformSectionCard(
                title: 'Partner & Managed Institute Growth (6 Months)',
                subtitle: 'Cumulative B2B partners and institutes deployed on custom domains',
                child: SizedBox(
                  height: 220,
                  child: growthChart.isEmpty
                      ? const Center(child: Text('No growth data yet'))
                      : LineChart(
                          LineChartData(
                            gridData: const FlGridData(show: true),
                            titlesData: FlTitlesData(
                              rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                              topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                              leftTitles: AxisTitles(
                                sideTitles: SideTitles(
                                  showTitles: true,
                                  reservedSize: 44,
                                  getTitlesWidget: (v, meta) => SideTitleWidget(
                                    axisSide: meta.axisSide,
                                    space: 6,
                                    child: Text(
                                      meta.formattedValue,
                                      maxLines: 1,
                                      softWrap: false,
                                      style: const TextStyle(fontSize: 10),
                                    ),
                                  ),
                                ),
                              ),
                              bottomTitles: AxisTitles(
                                sideTitles: SideTitles(
                                  showTitles: true,
                                  interval: 1,
                                  reservedSize: 28,
                                  getTitlesWidget: (v, _) {
                                    final idx = v.toInt();
                                    if ((v - idx).abs() > 0.01 || idx < 0 || idx >= growthChart.length) return const SizedBox.shrink();
                                    return Padding(
                                      padding: const EdgeInsets.only(top: 6),
                                      child: Text('${growthChart[idx]['month']}', style: const TextStyle(fontSize: 10)),
                                    );
                                  },
                                ),
                              ),
                            ),
                            borderData: FlBorderData(show: false),
                            lineBarsData: [
                              LineChartBarData(
                                spots: [
                                  for (int i = 0; i < growthChart.length; i++)
                                    FlSpot(i.toDouble(), ((growthChart[i]['institutes'] as num?) ?? 0).toDouble()),
                                ],
                                isCurved: true,
                                color: Theme.of(context).colorScheme.primary,
                                barWidth: 3,
                                dotData: const FlDotData(show: true),
                              ),
                            ],
                          ),
                        ),
                ),
              );

              final child2 = PlatformSectionCard(
                title: 'Revenue vs Invoiced Trend (6 Months)',
                subtitle: 'Verified subscription payments captured vs billed',
                child: Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: SizedBox(
                    height: 220,
                    child: revenueChart.isEmpty
                        ? const Center(child: Text('No billing history yet'))
                        : BarChart(
                            BarChartData(
                              gridData: const FlGridData(show: true),
                              titlesData: FlTitlesData(
                                rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                                topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                                leftTitles: AxisTitles(
                                  sideTitles: SideTitles(
                                    showTitles: true,
                                    reservedSize: 52,
                                    getTitlesWidget: (v, meta) => SideTitleWidget(
                                      axisSide: meta.axisSide,
                                      space: 6,
                                      child: Text(
                                        meta.formattedValue,
                                        maxLines: 1,
                                        softWrap: false,
                                        style: const TextStyle(fontSize: 10),
                                      ),
                                    ),
                                  ),
                                ),
                                bottomTitles: AxisTitles(
                                  sideTitles: SideTitles(
                                    showTitles: true,
                                    interval: 1,
                                    reservedSize: 28,
                                    getTitlesWidget: (v, _) {
                                      final idx = v.toInt();
                                      if ((v - idx).abs() > 0.01 || idx < 0 || idx >= revenueChart.length) return const SizedBox.shrink();
                                      return Padding(
                                        padding: const EdgeInsets.only(top: 6),
                                        child: Text('${revenueChart[idx]['month']}', style: const TextStyle(fontSize: 10)),
                                      );
                                    },
                                  ),
                                ),
                              ),
                              borderData: FlBorderData(show: false),
                              barGroups: [
                                for (int i = 0; i < revenueChart.length; i++)
                                  BarChartGroupData(
                                    x: i,
                                    barRods: [
                                      BarChartRodData(
                                        toY: ((revenueChart[i]['revenue'] as num?) ?? 0).toDouble(),
                                        color: const Color(0xFF10B981),
                                        width: 14,
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                      BarChartRodData(
                                        toY: ((revenueChart[i]['invoiced'] as num?) ?? 0).toDouble(),
                                        color: const Color(0xFF3B82F6),
                                        width: 14,
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                    ],
                                  ),
                              ],
                            ),
                          ),
                  ),
                ),
              );

              if (!twoCol) {
                return Column(children: [child1, const SizedBox(height: 16), child2]);
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: child1),
                  const SizedBox(width: 16),
                  Expanded(child: child2),
                ],
              );
            }),
            const SizedBox(height: 18),

            // Subscription Breakdown + System Health + Recent Registrations
            LayoutBuilder(builder: (ctx, c) {
              final twoCol = c.maxWidth >= 980;
              final left = PlatformSectionCard(
                title: 'Recent Partner Onboarding',
                trailing: [
                  TextButton(
                    onPressed: () => context.go('/platform/institutes'),
                    child: const Text('All Partners'),
                  ),
                ],
                child: Column(
                  children: recentRegs.isEmpty
                      ? [const Text('No partners onboarded yet')]
                      : recentRegs.map((s) {
                          return ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            leading: const CircleAvatar(child: Icon(Icons.apartment_rounded, size: 18)),
                            title: Text('${s['company_name'] ?? s['name']}', style: GoogleFonts.dmSans(fontWeight: FontWeight.w600)),
                            subtitle: Text('${s['partner_code'] ?? s['institute_code'] ?? ''} • ${s['institutes_count_reported'] ?? 0}/${s['max_institutes_quota'] ?? 25} institutes • ${s['owner_email'] ?? ''}'),
                            trailing: PlatformStatusBadge('${s['subscription_status'] ?? 'active'}'),
                            onTap: () => context.go('/platform/institutes/${s['id']}'),
                          );
                        }).toList(),
                ),
              );

              final right = Column(
                children: [
                  PlatformSectionCard(
                    title: 'Partner Licensing Distribution',
                    child: Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: subBreakdown.map((b) {
                        return Chip(
                          label: Text('${b['plan_name']}: ${b['count']} (${b['active_count']} active)'),
                        );
                      }).toList(),
                    ),
                  ),
                  const SizedBox(height: 16),
                  PlatformSectionCard(
                    title: 'System Health & Services',
                    child: health.isEmpty
                        ? const Text('All core services operational')
                        : Wrap(
                            spacing: 10,
                            runSpacing: 10,
                            children: health.map((h) {
                              return Chip(
                                avatar: Icon(
                                  Icons.circle,
                                  size: 10,
                                  color: '${h['status']}'.toLowerCase() == 'healthy'
                                      ? const Color(0xFF10B981)
                                      : const Color(0xFFF59E0B),
                                ),
                                label: Text('${h['service_name']} (${h['uptime_percent'] ?? 99.9}%)'),
                              );
                            }).toList(),
                          ),
                  ),
                ],
              );

              if (!twoCol) return Column(children: [left, const SizedBox(height: 16), right]);
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [Expanded(child: left), const SizedBox(width: 16), Expanded(child: right)],
              );
            }),
            const SizedBox(height: 18),

            // Partner Ecosystem Portfolio (CommonGrid + Bulk Actions + Filters)
            Builder(builder: (ctx) {
              final pAuth = ref.watch(platformAuthProvider);
              final canBulkPartner = pAuth.hasAnyPermission(const [
                'platform.institutes.update',
                'platform.institutes.suspend',
              ]);
              final lookups = ref.watch(platformLookupsProvider);
              final statusOpts = lookups.optionsFor('INSTITUTE_STATUS').map((e) => e.code).toList();
              final tierOpts = instituteComparison
                  .map((s) => '${s['subscription_tier'] ?? ''}'.trim())
                  .where((t) => t.isNotEmpty)
                  .toSet()
                  .toList();
              return SizedBox(
                height: 460,
                child: CommonGrid<Map<String, dynamic>>(
                  title: 'Partner Ecosystem Portfolio',
                  items: instituteComparison.map((e) => Map<String, dynamic>.from(e)).toList(),
                itemKey: (s) => '${s['id'] ?? s['partner_code'] ?? s['institute_code']}',
                enableSelection: canBulkPartner,
                loading: _loading,
                onRefresh: _load,
                hasActiveFilters: _sortBy != 'institutes_managed' || _sortOrder != 'DESC',
                onResetFilters: () {
                  setState(() {
                    _sortBy = 'institutes_managed';
                    _sortOrder = 'DESC';
                  });
                  _load();
                },
                onRowTap: (s) => context.go('/platform/institutes/${s['id']}'),
                onSortChanged: (colIdx, sortKey, asc) {
                  if (sortKey != null) {
                    setState(() {
                      _sortBy = sortKey;
                      _sortOrder = asc ? 'ASC' : 'DESC';
                    });
                    _load();
                  }
                },
                searchMatcher: (s) =>
                    '${s['company_name'] ?? s['name']} ${s['partner_code'] ?? s['institute_code'] ?? ''} ${s['subscription_tier'] ?? ''} ${s['subscription_status'] ?? ''}',
                filters: [
                  CommonGridFilter<Map<String, dynamic>>(
                    label: 'Status',
                    options: statusOpts.isNotEmpty
                        ? statusOpts
                        : const ['active', 'trial', 'grace_period', 'suspended'],
                    filterFn: (s, opt) =>
                        '${s['subscription_status'] ?? s['status']}'.toLowerCase() == opt.toLowerCase(),
                  ),
                  if (tierOpts.isNotEmpty)
                    CommonGridFilter<Map<String, dynamic>>(
                      label: 'Plan',
                      options: tierOpts,
                      filterFn: (s, opt) =>
                          '${s['subscription_tier'] ?? ''}'.toLowerCase() == opt.toLowerCase(),
                    ),
                ],
                bulkActions: canBulkPartner
                    ? (bCtx, selected) => [
                        PlatformPageHeader.secondaryButton(
                          context: bCtx,
                          onPressed: () => _bulkDashboardPartnerAction(selected, 'activate'),
                          icon: Icons.check_circle_outline,
                          label: 'Activate (${selected.length})',
                        ),
                        PlatformPageHeader.primaryButton(
                          onPressed: () => _bulkDashboardPartnerAction(selected, 'suspend'),
                          icon: Icons.pause_circle_outline,
                          label: 'Suspend (${selected.length})',
                          color: const Color(0xFFEF4444),
                        ),
                      ]
                    : null,
                columns: [
                  CommonGridColumn(
                    label: 'Partner Organization',
                    sortKey: 'name',
                    width: 220,
                    cellBuilder: (s) => Text(
                      '${s['company_name'] ?? s['name']}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                    ),
                  ),
                  CommonGridColumn(
                    label: 'Code',
                    sortKey: 'partner_code',
                    width: 115,
                    cellBuilder: (s) => Text('${s['partner_code'] ?? s['institute_code'] ?? '-'}'),
                  ),
                  CommonGridColumn(
                    label: 'Status',
                    sortKey: 'subscription_status',
                    width: 120,
                    cellBuilder: (s) => PlatformStatusBadge('${s['subscription_status'] ?? 'active'}'),
                  ),
                  CommonGridColumn(
                    label: 'Plan',
                    sortKey: 'subscription_tier',
                    width: 145,
                    cellBuilder: (s) => Text('${s['subscription_tier'] ?? '-'}'.replaceAll('_', ' ').toUpperCase()),
                  ),
                  CommonGridColumn(
                    label: 'Institutes / Quota',
                    sortKey: 'institutes_managed',
                    width: 130,
                    cellBuilder: (s) => Text('${s['institutes_managed'] ?? s['teachers'] ?? 0} / ${s['max_institutes_quota'] ?? 25}'),
                  ),
                  CommonGridColumn(
                    label: 'Students',
                    sortKey: 'students',
                    width: 95,
                    cellBuilder: (s) => Text('${s['students'] ?? 0}'),
                  ),
                  CommonGridColumn(
                    label: 'Base MRR',
                    sortKey: 'monthly_base_fee',
                    width: 120,
                    cellBuilder: (s) => Text(formatInr(s['monthly_base_fee'] as num?)),
                  ),
                  CommonGridColumn(
                    label: 'Storage (MB)',
                    sortKey: 'storage_mb',
                    width: 110,
                    cellBuilder: (s) => Text('${s['storage_mb'] ?? 0}'),
                  ),
                ],
                mobileCardBuilder: (mCtx, s) => Card(
                  margin: const EdgeInsets.only(bottom: 8),
                  child: ListTile(
                    title: Text('${s['company_name'] ?? s['name']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                    subtitle: Text('${s['partner_code'] ?? ''} • ${s['institutes_managed'] ?? 0}/${s['max_institutes_quota'] ?? 25} institutes'),
                    trailing: PlatformStatusBadge('${s['subscription_status'] ?? 'active'}'),
                    onTap: () => context.go('/platform/institutes/${s['id']}'),
                  ),
                ),
                ),
              );
            }),
            const SizedBox(height: 18),
            PlatformSectionCard(
              title: 'Recent Company & Partner Audit Timeline',
              trailing: [
                TextButton(onPressed: () => context.go('/platform/audit-logs'), child: const Text('Full Audit Logs')),
              ],
              child: recentActivity.isEmpty
                  ? const Text('No platform audit events recorded yet.')
                  : Column(
                      children: recentActivity.map((a) {
                        return ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: PlatformStatusBadge('${a['status'] ?? 'success'}'),
                          title: Text('${a['action']} • ${a['resource']}', style: GoogleFonts.dmSans(fontWeight: FontWeight.w600, fontSize: 13)),
                          subtitle: Text('${a['actor_email'] ?? 'System'} • ${a['created_at'] ?? ''}'),
                        );
                      }).toList(),
                    ),
            ),
          ],
        ],
      ),
    );
  }
}
