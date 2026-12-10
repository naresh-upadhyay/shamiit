import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shamiit_core/shamiit_core.dart';

class MasterDashboardScreen extends StatefulWidget {
  const MasterDashboardScreen({super.key});

  @override
  State<MasterDashboardScreen> createState() => _MasterDashboardScreenState();
}

class _MasterDashboardScreenState extends State<MasterDashboardScreen> {
  final _api = MasterApiService();
  bool _loading = true;
  String? _error;
  int _days = 90;
  Map<String, dynamic> _kpis = {};
  List<Map<String, dynamic>> _recentPartners = [];
  List<Map<String, dynamic>> _recentAudit = [];
  List<Map<String, dynamic>> _growthChart = [];
  List<Map<String, dynamic>> _revenueChart = [];
  List<Map<String, dynamic>> _planBreakdown = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await _api.get('/api/master/dashboard', query: {'days': _days});
      final data = Map<String, dynamic>.from(res['data'] ?? {});
      if (!mounted) return;
      setState(() {
        _kpis = Map<String, dynamic>.from(data['kpis'] ?? {});
        _recentPartners = List<Map<String, dynamic>>.from(
          (data['recent_partners'] as List? ?? []).map((e) => Map<String, dynamic>.from(e)),
        );
        _recentAudit = List<Map<String, dynamic>>.from(
          (data['recent_audit'] as List? ?? []).map((e) => Map<String, dynamic>.from(e)),
        );
        _growthChart = List<Map<String, dynamic>>.from(
          (data['growth_chart'] as List? ?? []).map((e) => Map<String, dynamic>.from(e)),
        );
        _revenueChart = List<Map<String, dynamic>>.from(
          (data['revenue_chart'] as List? ?? []).map((e) => Map<String, dynamic>.from(e)),
        );
        _planBreakdown = List<Map<String, dynamic>>.from(
          (data['plan_breakdown'] as List? ?? []).map((e) => Map<String, dynamic>.from(e)),
        );
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString().replaceFirst('Exception: ', '');
        _loading = false;
      });
    }
  }

  String _num(dynamic v) => '${v ?? 0}';

  String _inr(dynamic v) {
    final d = double.tryParse('${v ?? 0}') ?? 0.0;
    return '₹${d.toStringAsFixed(0)}';
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.error_outline, color: cs.error, size: 42),
              const SizedBox(height: 12),
              Text(_error!, textAlign: TextAlign.center),
              const SizedBox(height: 12),
              FilledButton.icon(onPressed: _load, icon: const Icon(Icons.refresh), label: const Text('Retry')),
            ],
          ),
        ),
      );
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MasterPageHeader(
            eyebrow: 'SaaS & Partner Command Center',
            title: 'Master Owner Dashboard',
            subtitle: 'Live EduSHAMIIT partner metrics, recurring revenue, school fleet telemetry & governance.',
            icon: Icons.space_dashboard_rounded,
            isLoading: _loading,
            onRefresh: _load,
            actions: [
              SizedBox(
                width: 172,
                child: DropdownButtonFormField<int>(
                  isExpanded: true,
                  value: _days,
                  decoration: const InputDecoration(isDense: true),
                  items: const [
                    DropdownMenuItem(value: 30, child: Text('Last 30 Days', overflow: TextOverflow.ellipsis)),
                    DropdownMenuItem(value: 90, child: Text('Last 90 Days', overflow: TextOverflow.ellipsis)),
                    DropdownMenuItem(value: 180, child: Text('Last 6 Months', overflow: TextOverflow.ellipsis)),
                  ],
                  onChanged: (v) {
                    if (v != null) {
                      setState(() => _days = v);
                      _load();
                    }
                  },
                ),
              ),
              MasterPageHeader.secondaryButton(
                context: context,
                onPressed: () => context.go('/console/analytics'),
                icon: Icons.trending_up_rounded,
                label: 'Analytics',
              ),
              MasterPageHeader.primaryButton(
                onPressed: () => context.go('/console/partners'),
                icon: Icons.add_business_rounded,
                label: '+ Partners',
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Compact Horizontal KPI Strip
          LayoutBuilder(
            builder: (context, constraints) {
              final w = constraints.maxWidth;
              final cols = w >= 1100 ? 4 : (w >= 620 ? 2 : 1);
              final cardWidth = (w - (cols - 1) * 14) / cols;
              return Wrap(
                spacing: 14,
                runSpacing: 14,
                children: [
                  SizedBox(
                    width: cardWidth,
                    child: MasterKpiCard(
                      label: 'Total Partners',
                      value: _num(_kpis['total_partners']),
                      sublabel: '${_num(_kpis['active_partners'])} active • ${_num(_kpis['trial_partners'])} trial',
                      icon: Icons.apartment_rounded,
                      color: const Color(0xFF10B981),
                    ),
                  ),
                  SizedBox(
                    width: cardWidth,
                    child: MasterKpiCard(
                      label: 'Monthly Run-Rate (MRR)',
                      value: _inr(_kpis['mrr_inr']),
                      sublabel: 'Collected: ${_inr(_kpis['collected_revenue'])}',
                      icon: Icons.currency_rupee_rounded,
                      color: const Color(0xFF0EA5E9),
                    ),
                  ),
                  SizedBox(
                    width: cardWidth,
                    child: MasterKpiCard(
                      label: 'Schools Under Partners',
                      value: _num(_kpis['total_schools_managed']),
                      sublabel: '${_num(_kpis['total_students_managed'])} active students',
                      icon: Icons.school_outlined,
                      color: const Color(0xFF8B5CF6),
                    ),
                  ),
                  SizedBox(
                    width: cardWidth,
                    child: MasterKpiCard(
                      label: 'Partner Fleet Health',
                      value: '${_kpis['avg_health_score'] ?? 100}%',
                      sublabel: '${_num(_kpis['pending_invoices'])} pending • ${_num(_kpis['suspended_partners'])} suspended',
                      icon: Icons.monitor_heart_outlined,
                      color: const Color(0xFFF59E0B),
                    ),
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 16),

          // Row 1: Growth Spline + Revenue Bars (EduSHAMIIT PlatformDashboard pattern)
          LayoutBuilder(
            builder: (context, constraints) {
              final wide = constraints.maxWidth >= 900;
              final chart1 = MasterSectionCard(
                title: 'Partner & Managed Campus Growth (6 Months)',
                subtitle: 'Cumulative campuses onboarded under active EduSHAMIIT partners',
                child: SizedBox(
                  height: 215,
                  child: _growthChart.isEmpty
                      ? const Center(child: Text('No growth history yet'))
                      : LineChart(
                          LineChartData(
                            gridData: const FlGridData(show: true),
                            borderData: FlBorderData(show: false),
                            titlesData: FlTitlesData(
                              rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                              topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                              leftTitles: AxisTitles(
                                sideTitles: SideTitles(
                                  showTitles: true,
                                  reservedSize: 40,
                                  getTitlesWidget: (v, meta) => SideTitleWidget(
                                    axisSide: meta.axisSide,
                                    space: 6,
                                    child: Text(meta.formattedValue, style: const TextStyle(fontSize: 10)),
                                  ),
                                ),
                              ),
                              bottomTitles: AxisTitles(
                                sideTitles: SideTitles(
                                  showTitles: true,
                                  interval: 1,
                                  reservedSize: 26,
                                  getTitlesWidget: (v, _) {
                                    final idx = v.toInt();
                                    if ((v - idx).abs() > 0.01 || idx < 0 || idx >= _growthChart.length) {
                                      return const SizedBox.shrink();
                                    }
                                    return Padding(
                                      padding: const EdgeInsets.only(top: 6),
                                      child: Text('${_growthChart[idx]['month']}', style: const TextStyle(fontSize: 10)),
                                    );
                                  },
                                ),
                              ),
                            ),
                            lineBarsData: [
                              LineChartBarData(
                                spots: [
                                  for (int i = 0; i < _growthChart.length; i++)
                                    FlSpot(i.toDouble(), ((_growthChart[i]['schools'] as num?) ?? 0).toDouble()),
                                ],
                                isCurved: true,
                                color: cs.primary,
                                barWidth: 3,
                                dotData: const FlDotData(show: true),
                                belowBarData: BarAreaData(show: true, color: cs.primary.withValues(alpha: 0.1)),
                              ),
                            ],
                          ),
                        ),
                ),
              );

              final chart2 = MasterSectionCard(
                title: 'Revenue vs Invoiced Trend (6 Months)',
                subtitle: 'Verified GST invoice cash collected vs issued ledger',
                child: SizedBox(
                  height: 215,
                  child: _revenueChart.isEmpty
                      ? const Center(child: Text('No billing history yet'))
                      : BarChart(
                          BarChartData(
                            gridData: const FlGridData(show: true),
                            borderData: FlBorderData(show: false),
                            titlesData: FlTitlesData(
                              rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                              topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                              leftTitles: AxisTitles(
                                sideTitles: SideTitles(
                                  showTitles: true,
                                  reservedSize: 48,
                                  getTitlesWidget: (v, meta) => SideTitleWidget(
                                    axisSide: meta.axisSide,
                                    space: 6,
                                    child: Text(meta.formattedValue, style: const TextStyle(fontSize: 10)),
                                  ),
                                ),
                              ),
                              bottomTitles: AxisTitles(
                                sideTitles: SideTitles(
                                  showTitles: true,
                                  interval: 1,
                                  reservedSize: 26,
                                  getTitlesWidget: (v, _) {
                                    final idx = v.toInt();
                                    if ((v - idx).abs() > 0.01 || idx < 0 || idx >= _revenueChart.length) {
                                      return const SizedBox.shrink();
                                    }
                                    return Padding(
                                      padding: const EdgeInsets.only(top: 6),
                                      child: Text('${_revenueChart[idx]['month']}', style: const TextStyle(fontSize: 10)),
                                    );
                                  },
                                ),
                              ),
                            ),
                            barGroups: [
                              for (int i = 0; i < _revenueChart.length; i++)
                                BarChartGroupData(
                                  x: i,
                                  barsSpace: 4,
                                  barRods: [
                                    BarChartRodData(
                                      toY: ((_revenueChart[i]['invoiced'] as num?) ?? 0).toDouble(),
                                      color: const Color(0xFF6366F1),
                                      width: 10,
                                      borderRadius: BorderRadius.circular(3),
                                    ),
                                    BarChartRodData(
                                      toY: ((_revenueChart[i]['collected'] as num?) ?? 0).toDouble(),
                                      color: const Color(0xFF10B981),
                                      width: 10,
                                      borderRadius: BorderRadius.circular(3),
                                    ),
                                  ],
                                ),
                            ],
                          ),
                        ),
                ),
              );

              if (wide) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: chart1),
                    const SizedBox(width: 16),
                    Expanded(child: chart2),
                  ],
                );
              }
              return Column(children: [chart1, const SizedBox(height: 16), chart2]);
            },
          ),
          const SizedBox(height: 16),

          // Row 2: Partners Quota Table + Plan Breakdown / Audit Feed
          LayoutBuilder(
            builder: (context, constraints) {
              final wide = constraints.maxWidth >= 960;
              final partnerCard = MasterSectionCard(
                title: 'Recent EduSHAMIIT Partners & Quota Usage',
                subtitle: 'Select any partner to inspect domains, GST billing, Storage documents & API keys',
                actions: [
                  TextButton.icon(
                    onPressed: () => context.go('/console/partners'),
                    icon: const Icon(Icons.arrow_forward, size: 16),
                    label: const Text('All Partners'),
                  ),
                ],
                child: _recentPartners.isEmpty
                    ? const Padding(padding: EdgeInsets.symmetric(vertical: 24), child: Center(child: Text('No partners onboarded yet.')))
                    : SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: DataTable(
                          showCheckboxColumn: false,
                          columns: const [
                            DataColumn(label: Text('Code')),
                            DataColumn(label: Text('Company')),
                            DataColumn(label: Text('Plan')),
                            DataColumn(label: Text('Quota')),
                            DataColumn(label: Text('MRR')),
                            DataColumn(label: Text('Health')),
                            DataColumn(label: Text('Status')),
                          ],
                          rows: _recentPartners.map((p) {
                            final rep = int.tryParse('${p['schools_count_reported'] ?? 0}') ?? 0;
                            final maxQ = int.tryParse('${p['max_schools_quota'] ?? 1}') ?? 1;
                            final pct = (rep / (maxQ > 0 ? maxQ : 1)).clamp(0.0, 1.0);
                            return DataRow(
                              onSelectChanged: (_) => context.go('/console/partners/${p['id']}'),
                              cells: [
                                DataCell(Text('${p['partner_code'] ?? ''}', style: const TextStyle(fontWeight: FontWeight.w700))),
                                DataCell(Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Text('${p['company_name'] ?? ''}', style: const TextStyle(fontWeight: FontWeight.w600)),
                                    Text('${p['primary_domain'] ?? p['owner_email'] ?? ''}',
                                        style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant)),
                                  ],
                                )),
                                DataCell(Text('${p['plan_code'] ?? ''}')),
                                DataCell(SizedBox(
                                  width: 110,
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text('$rep / $maxQ schools', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
                                      const SizedBox(height: 4),
                                      ClipRRect(
                                        borderRadius: BorderRadius.circular(4),
                                        child: LinearProgressIndicator(value: pct, minHeight: 5),
                                      ),
                                    ],
                                  ),
                                )),
                                DataCell(Text(_inr(p['monthly_base_fee']), style: const TextStyle(fontWeight: FontWeight.w700))),
                                DataCell(Text('${p['health_score'] ?? 100}%')),
                                DataCell(MasterStatusBadge('${p['status'] ?? 'trial'}')),
                              ],
                            );
                          }).toList(),
                        ),
                      ),
              );

              final sideCard = MasterSectionCard(
                title: 'Plan Mix & Governance Audit',
                subtitle: 'Distribution by license tier & recent owner actions',
                actions: [
                  TextButton(onPressed: () => context.go('/console/audit-logs'), child: const Text('Audit Logs')),
                ],
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final b in _planBreakdown)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                '${b['plan_code']}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.dmSans(fontSize: 12.5, fontWeight: FontWeight.w700),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text('${b['partners_count']} partners • ${_inr(b['mrr_inr'])}',
                                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                          ],
                        ),
                      ),
                    const Divider(),
                    for (final a in _recentAudit.take(5))
                      ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(
                          Icons.verified_user_outlined,
                          size: 17,
                          color: '${a['severity']}' == 'warning' ? Colors.amber : cs.primary,
                        ),
                        title: Text('${a['action'] ?? ''}', style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12.5)),
                        subtitle: Text('${a['actor_email'] ?? 'system'} • ${a['resource_type'] ?? ''}',
                            maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11)),
                      ),
                    const Divider(),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        ActionChip(
                          avatar: const Icon(Icons.hub_outlined, size: 15),
                          label: const Text('API Gateway'),
                          onPressed: () => context.go('/console/api-gateway'),
                        ),
                        ActionChip(
                          avatar: const Icon(Icons.dns_outlined, size: 15),
                          label: const Text('Custom Domains'),
                          onPressed: () => context.go('/console/domains'),
                        ),
                        ActionChip(
                          avatar: const Icon(Icons.monitor_heart_outlined, size: 15),
                          label: const Text('Supabase Infra'),
                          onPressed: () => context.go('/console/infra'),
                        ),
                      ],
                    ),
                  ],
                ),
              );

              if (wide) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 7, child: partnerCard),
                    const SizedBox(width: 16),
                    Expanded(flex: 4, child: sideCard),
                  ],
                );
              }
              return Column(children: [partnerCard, const SizedBox(height: 16), sideCard]);
            },
          ),
        ],
      ),
    );
  }
}
