import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:shamiit_core/shamiit_core.dart';

class MasterAnalyticsScreen extends StatefulWidget {
  const MasterAnalyticsScreen({super.key});

  @override
  State<MasterAnalyticsScreen> createState() => _MasterAnalyticsScreenState();
}

class _MasterAnalyticsScreenState extends State<MasterAnalyticsScreen> with SingleTickerProviderStateMixin {
  final _api = MasterApiService();
  late final TabController _tabCtrl;
  bool _loading = true;
  int _days = 90;
  Map<String, dynamic> _data = {};

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 3, vsync: this);
    _load();
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final res = await _api.get('/api/master/analytics', query: {'days': _days});
      if (!mounted) return;
      setState(() {
        _data = Map<String, dynamic>.from(res['data'] ?? {});
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      showMasterToast(context, e.toString().replaceFirst('Exception: ', ''), isError: true);
    }
  }

  List<Map<String, dynamic>> _list(String key) =>
      List<Map<String, dynamic>>.from((_data[key] as List? ?? []).map((e) => Map<String, dynamic>.from(e)));

  String _inr(dynamic v) => '₹${(double.tryParse('${v ?? 0}') ?? 0).toStringAsFixed(0)}';

  @override
  Widget build(BuildContext context) {
    final kpis = Map<String, dynamic>.from(_data['kpis'] ?? {});
    final monthly = _list('monthly_series');
    final planMix = _list('plan_mix');
    final regional = _list('regional_distribution');
    final adoption = _list('entitlement_adoption');
    final topPartners = _list('top_partners');
    final mrr = double.tryParse('${kpis['mrr_inr'] ?? 0}') ?? 0;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MasterPageHeader(
            eyebrow: 'B2B BUSINESS INTELLIGENCE',
            title: 'SaaS & Partner Revenue Analytics',
            subtitle: 'MRR/ARR run-rate, plan revenue mix, regional campus coverage & module entitlement adoption.',
            icon: Icons.trending_up_rounded,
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
                    DropdownMenuItem(value: 180, child: Text('Last 180 Days', overflow: TextOverflow.ellipsis)),
                  ],
                  onChanged: (v) {
                    if (v != null) {
                      setState(() => _days = v);
                      _load();
                    }
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          MasterTabBar(
            controller: _tabCtrl,
            tabs: const [
              MasterTabItem(label: 'Revenue & Run-Rate', icon: Icons.currency_rupee_rounded),
              MasterTabItem(label: 'Regional & Plan Mix', icon: Icons.pie_chart_outline_rounded),
              MasterTabItem(label: 'Module Adoption & Fleet', icon: Icons.extension_outlined),
            ],
          ),
          const SizedBox(height: 16),
          if (_loading)
            const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator()))
          else ...[
            LayoutBuilder(
              builder: (context, c) {
                final w = c.maxWidth;
                final cols = w >= 1100 ? 4 : (w >= 620 ? 2 : 1);
                final cw = (w - (cols - 1) * 14) / cols;
                return Wrap(
                  spacing: 14,
                  runSpacing: 14,
                  children: [
                    SizedBox(
                      width: cw,
                      child: MasterKpiCard(
                        label: 'MRR Run-Rate',
                        value: _inr(mrr),
                        sublabel: 'ARR: ${_inr(mrr * 12)}',
                        icon: Icons.currency_rupee_rounded,
                        color: const Color(0xFF10B981),
                      ),
                    ),
                    SizedBox(
                      width: cw,
                      child: MasterKpiCard(
                        label: 'ARPU / Active Partner',
                        value: _inr(kpis['arpu_inr']),
                        sublabel: '${kpis['active_partners'] ?? 0} active • ${kpis['trial_partners'] ?? 0} trial',
                        icon: Icons.account_balance_wallet_outlined,
                        color: const Color(0xFF0EA5E9),
                      ),
                    ),
                    SizedBox(
                      width: cw,
                      child: MasterKpiCard(
                        label: 'Schools & Students',
                        value: '${kpis['total_schools'] ?? 0} schools',
                        sublabel: '${kpis['total_students'] ?? 0} total learners',
                        icon: Icons.school_outlined,
                        color: const Color(0xFF8B5CF6),
                      ),
                    ),
                    SizedBox(
                      width: cw,
                      child: MasterKpiCard(
                        label: 'Avg Telemetry Health',
                        value: '${kpis['avg_health_score'] ?? 100}%',
                        sublabel: 'Across ${kpis['total_partners'] ?? 0} partner fleets',
                        icon: Icons.health_and_safety_outlined,
                        color: const Color(0xFFF59E0B),
                      ),
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: 16),
            AnimatedBuilder(
              animation: _tabCtrl,
              builder: (context, _) {
                final idx = _tabCtrl.index;
                if (idx == 0) {
                  return Column(
                    children: [
                      MasterSectionCard(
                        title: 'MRR Run-Rate vs Cash Collection (6 Months)',
                        subtitle: 'Historical licensing run-rate alongside paid invoice cash',
                        child: SizedBox(
                          height: 240,
                          child: monthly.isEmpty
                              ? const Center(child: Text('No monthly series'))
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
                                          reservedSize: 48,
                                          getTitlesWidget: (v, meta) => SideTitleWidget(
                                            axisSide: meta.axisSide,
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
                                            final i = v.toInt();
                                            if ((v - i).abs() > 0.01 || i < 0 || i >= monthly.length) return const SizedBox.shrink();
                                            return Padding(
                                              padding: const EdgeInsets.only(top: 6),
                                              child: Text('${monthly[i]['month']}', style: const TextStyle(fontSize: 10)),
                                            );
                                          },
                                        ),
                                      ),
                                    ),
                                    lineBarsData: [
                                      LineChartBarData(
                                        spots: [
                                          for (int i = 0; i < monthly.length; i++)
                                            FlSpot(i.toDouble(), ((monthly[i]['mrr_run_rate'] as num?) ?? 0).toDouble()),
                                        ],
                                        isCurved: true,
                                        color: const Color(0xFF10B981),
                                        barWidth: 3,
                                        belowBarData: BarAreaData(show: true, color: const Color(0xFF10B981).withValues(alpha: 0.12)),
                                      ),
                                      LineChartBarData(
                                        spots: [
                                          for (int i = 0; i < monthly.length; i++)
                                            FlSpot(i.toDouble(), ((monthly[i]['collected_cash'] as num?) ?? 0).toDouble()),
                                        ],
                                        isCurved: true,
                                        color: const Color(0xFF0EA5E9),
                                        barWidth: 2.5,
                                      ),
                                    ],
                                  ),
                                ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      MasterSectionCard(
                        title: 'Top Partners Leaderboard',
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: DataTable(
                            showCheckboxColumn: false,
                            columns: const [
                              DataColumn(label: Text('Code')),
                              DataColumn(label: Text('Partner')),
                              DataColumn(label: Text('Region')),
                              DataColumn(label: Text('Plan')),
                              DataColumn(label: Text('Schools')),
                              DataColumn(label: Text('Students')),
                              DataColumn(label: Text('MRR')),
                              DataColumn(label: Text('Status')),
                            ],
                            rows: topPartners.map((p) {
                              return DataRow(
                                onSelectChanged: (_) => context.go('/console/partners/${p['id']}'),
                                cells: [
                                  DataCell(Text('${p['partner_code']}', style: const TextStyle(fontWeight: FontWeight.w700))),
                                  DataCell(Text('${p['company_name']}')),
                                  DataCell(Text('${p['region']}')),
                                  DataCell(Text('${p['plan_code']}')),
                                  DataCell(Text('${p['schools_count_reported']} / ${p['max_schools_quota']}')),
                                  DataCell(Text('${p['students_count_reported']}')),
                                  DataCell(Text(_inr(p['monthly_base_fee']), style: const TextStyle(fontWeight: FontWeight.w700))),
                                  DataCell(MasterStatusBadge('${p['status']}')),
                                ],
                              );
                            }).toList(),
                          ),
                        ),
                      ),
                    ],
                  );
                }
                if (idx == 1) {
                  final palette = [const Color(0xFF10B981), const Color(0xFF0EA5E9), const Color(0xFF8B5CF6), const Color(0xFFF59E0B)];
                  return LayoutBuilder(
                    builder: (context, c) {
                      final wide = c.maxWidth >= 820;
                      final pieCard = MasterSectionCard(
                        title: 'Plan Revenue Mix',
                        child: planMix.isEmpty
                            ? const SizedBox(height: 180, child: Center(child: Text('No plans active')))
                            : LayoutBuilder(
                                builder: (context, pc) {
                                  final stackPie = pc.maxWidth < 460;
                                  final chart = SizedBox(
                                    height: 180,
                                    width: stackPie ? double.infinity : null,
                                    child: PieChart(
                                      PieChartData(
                                        centerSpaceRadius: 34,
                                        sections: [
                                          for (int i = 0; i < planMix.length; i++)
                                            PieChartSectionData(
                                              value: (double.tryParse('${planMix[i]['mrr_inr'] ?? 1}') ?? 1).clamp(1, 99999999),
                                              color: palette[i % palette.length],
                                              title: '${planMix[i]['partners']}',
                                              radius: 42,
                                              titleStyle: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800),
                                            ),
                                        ],
                                      ),
                                    ),
                                  );
                                  final legend = Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      for (int i = 0; i < planMix.length; i++)
                                        Padding(
                                          padding: const EdgeInsets.only(bottom: 8),
                                          child: Row(
                                            children: [
                                              Container(width: 12, height: 12, decoration: BoxDecoration(color: palette[i % palette.length], borderRadius: BorderRadius.circular(3))),
                                              const SizedBox(width: 8),
                                              Expanded(child: Text('${planMix[i]['plan_code']} (${_inr(planMix[i]['mrr_inr'])})', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600))),
                                            ],
                                          ),
                                        ),
                                    ],
                                  );
                                  if (stackPie) {
                                    return Column(children: [chart, const SizedBox(height: 12), legend]);
                                  }
                                  return SizedBox(
                                    height: 210,
                                    child: Row(
                                      children: [
                                        Expanded(child: chart),
                                        const SizedBox(width: 12),
                                        Expanded(child: legend),
                                      ],
                                    ),
                                  );
                                },
                              ),
                      );
                      final regionCard = MasterSectionCard(
                        title: 'Regional Partner Footprint',
                        child: Column(
                          children: regional.map((r) {
                            return ListTile(
                              dense: true,
                              leading: const Icon(Icons.public_rounded),
                              title: Text('${r['region']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                              subtitle: Text('${r['partners']} partners • ${r['schools']} schools • ${r['students']} students'),
                              trailing: Text(_inr(r['mrr_inr']), style: const TextStyle(fontWeight: FontWeight.w700)),
                            );
                          }).toList(),
                        ),
                      );
                      if (wide) {
                        return Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(child: pieCard),
                            const SizedBox(width: 16),
                            Expanded(child: regionCard),
                          ],
                        );
                      }
                      return Column(children: [pieCard, const SizedBox(height: 16), regionCard]);
                    },
                  );
                }
                return MasterSectionCard(
                  title: 'Module Entitlement Adoption Across Partners',
                  child: adoption.isEmpty
                      ? const Padding(padding: EdgeInsets.all(20), child: Text('No entitlement records yet.'))
                      : Column(
                          children: adoption.map((a) {
                            final en = int.tryParse('${a['enabled_partners'] ?? 0}') ?? 0;
                            final tot = int.tryParse('${a['total_rows'] ?? 1}') ?? 1;
                            final pct = (en / (tot > 0 ? tot : 1)).clamp(0.0, 1.0);
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 12),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      Text('${a['module_key']}'.replaceAll('_', ' ').toUpperCase(), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5)),
                                      Text('$en / $tot partners enabled'),
                                    ],
                                  ),
                                  const SizedBox(height: 5),
                                  ClipRRect(borderRadius: BorderRadius.circular(5), child: LinearProgressIndicator(value: pct, minHeight: 7)),
                                ],
                              ),
                            );
                          }).toList(),
                        ),
                );
              },
            ),
          ],
        ],
      ),
    );
  }
}
