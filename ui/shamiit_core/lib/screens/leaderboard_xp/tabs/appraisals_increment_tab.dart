import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../providers/leaderboard_xp_provider.dart';
import '../widgets/xp_theme_and_header.dart';

import 'package:shamiit_core/widgets/resizable_data_table.dart';
import 'package:shamiit_core/services/system_lookup_service.dart';
class AppraisalsIncrementTab extends ConsumerStatefulWidget {
  final bool canManage;
  final VoidCallback onChanged;

  const AppraisalsIncrementTab({
    super.key,
    required this.canManage,
    required this.onChanged,
  });

  @override
  ConsumerState<AppraisalsIncrementTab> createState() =>
      _AppraisalsIncrementTabState();
}

class _AppraisalsIncrementTabState
    extends ConsumerState<AppraisalsIncrementTab> {
  final _cycleNameCtrl =
      TextEditingController(text: 'FY 2026-27 Merit & Increment Review');
  String _scopeFilter = 'ALL';
  bool _savingWeights = false;
  bool _simulating = false;
  bool _applying = false;
  bool _weightsHydrated = false;

  double _wXp = 35;
  double _wWork = 25;
  double _wAtt = 20;
  double _wLms = 15;
  double _wSla = 5;

  double _tierSMin = 90;
  double _tierSInc = 18;
  double _tierAMin = 75;
  double _tierAInc = 12;
  double _tierBMin = 55;
  double _tierBInc = 7;
  double _tierCInc = 2.5;

  @override
  void dispose() {
    _cycleNameCtrl.dispose();
    super.dispose();
  }

  void _hydrateWeightsIfNeeded(Map<String, dynamic> cfg) {
    if (_weightsHydrated || cfg.isEmpty) return;
    _weightsHydrated = true;
    _wXp = (cfg['xp_weight_pct'] as num?)?.toDouble() ?? 35;
    _wWork = (cfg['work_delivery_weight_pct'] as num?)?.toDouble() ?? 25;
    _wAtt = (cfg['attendance_weight_pct'] as num?)?.toDouble() ?? 20;
    _wLms = (cfg['lms_training_weight_pct'] as num?)?.toDouble() ?? 15;
    _wSla = (cfg['sla_weight_pct'] as num?)?.toDouble() ?? 5;
    _tierSMin = (cfg['tier_s_min_score'] as num?)?.toDouble() ?? 90;
    _tierSInc = (cfg['tier_s_increment_pct'] as num?)?.toDouble() ?? 18;
    _tierAMin = (cfg['tier_a_min_score'] as num?)?.toDouble() ?? 75;
    _tierAInc = (cfg['tier_a_increment_pct'] as num?)?.toDouble() ?? 12;
    _tierBMin = (cfg['tier_b_min_score'] as num?)?.toDouble() ?? 55;
    _tierBInc = (cfg['tier_b_increment_pct'] as num?)?.toDouble() ?? 7;
    _tierCInc = (cfg['tier_c_increment_pct'] as num?)?.toDouble() ?? 2.5;
  }

  double get _totalWeight => _wXp + _wWork + _wAtt + _wLms + _wSla;

  Future<void> _saveWeights() async {
    setState(() => _savingWeights = true);
    try {
      await ref.read(leaderboardXpProvider.notifier).saveAppraisalKpiConfig({
        'xp_weight_pct': _wXp,
        'work_delivery_weight_pct': _wWork,
        'attendance_weight_pct': _wAtt,
        'lms_training_weight_pct': _wLms,
        'sla_weight_pct': _wSla,
        'tier_s_min_score': _tierSMin,
        'tier_s_increment_pct': _tierSInc,
        'tier_a_min_score': _tierAMin,
        'tier_a_increment_pct': _tierAInc,
        'tier_b_min_score': _tierBMin,
        'tier_b_increment_pct': _tierBInc,
        'tier_c_increment_pct': _tierCInc,
        'auto_apply_on_approval': true,
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
              content:
                  Text('KPI Weights & Merit Matrix updated for cycle scoring.')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Failed to save weights: $e')));
      }
    } finally {
      if (mounted) setState(() => _savingWeights = false);
    }
  }

  Future<void> _simulateCycle(String financialYear) async {
    final name = _cycleNameCtrl.text.trim();
    if (name.isEmpty) return;
    setState(() => _simulating = true);
    try {
      await ref.read(leaderboardXpProvider.notifier).simulateAppraisalCycle(
            cycleName: name,
            financialYear: financialYear,
            scopeFilter: _scopeFilter,
          );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
              content: Text(
                  'Workforce merit simulation completed across XP, Work Sprints, Attendance & LMS!')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Simulation failed: $e')));
      }
    } finally {
      if (mounted) setState(() => _simulating = false);
    }
  }

  Future<void> _approveAndApply(String cycleId, String cycleName) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        final c = XpThemeColors.of(ctx);
        return XpPremiumDialog(
          icon: Icons.payments_rounded,
          title: 'Approve & Apply Increments to Payroll',
          subtitle: cycleName,
          maxWidth: 460,
          body: Text(
            'This will approve all non-held staff increment proposals and automatically update their active gross & net salary structures in Payroll (staff_salary_structures). Continue?',
            style: TextStyle(fontSize: 13, color: c.textPrimary, height: 1.45),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel')),
            ElevatedButton.icon(
              onPressed: () => Navigator.pop(ctx, true),
              icon: const Icon(Icons.check_circle_rounded, size: 16),
              label: const Text('Approve & Apply Payroll'),
              style: ElevatedButton.styleFrom(
                backgroundColor: XpPalette.emerald,
                foregroundColor: Colors.white,
              ),
            ),
          ],
        );
      },
    );
    if (ok != true) return;
    setState(() => _applying = true);
    try {
      final res = await ref
          .read(leaderboardXpProvider.notifier)
          .approveAndApplyCycle(cycleId);
      if (mounted) {
        final applied = res['applied_count'] ?? 0;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text(
                  'Merit cycle approved! Updated $applied staff salary structures in Payroll.')),
        );
        widget.onChanged();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Apply failed: $e')));
      }
    } finally {
      if (mounted) setState(() => _applying = false);
    }
  }

  Future<void> _editProposalDialog(Map<String, dynamic> prop) async {
    final pctCtrl = TextEditingController(
        text: (prop['approved_increment_pct'] ?? 0).toString());
    final notesCtrl =
        TextEditingController(text: prop['manager_notes']?.toString() ?? '');
    String status = prop['proposal_status']?.toString() ?? 'PENDING';
    if (status == 'APPLIED') return;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) {
          final c = XpThemeColors.of(ctx);
          return XpPremiumDialog(
            icon: Icons.tune_rounded,
            title: 'Review Merit Increment',
            subtitle:
                '${prop['employee_name']} • ${prop['department'] ?? 'Operations'}',
            maxWidth: 440,
            body: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Composite Score: ${prop['composite_score']}% (Tier ${prop['performance_tier']}) • Recommended: ${prop['recommended_increment_pct']}%',
                  style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: c.textSecondary),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: pctCtrl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  style: TextStyle(color: c.textPrimary),
                  decoration: xpInputDecoration(c, 'Approved Increment %',
                      prefixIcon: Icons.percent_rounded),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  value: const ['PENDING', 'APPROVED', 'HOLD'].contains(status)
                      ? status
                      : 'PENDING',
                  decoration: xpInputDecoration(c, 'Decision Status'),
                  items: SystemLookupService.instance.cachedOptions('XP_APPRAISAL_STATUS', platformMode: false, fallback: const [SystemLookupOption(code: 'PENDING', label: 'Pending'), SystemLookupOption(code: 'APPROVED', label: 'Approved'), SystemLookupOption(code: 'HOLD', label: 'On Hold')]).map((o) => DropdownMenuItem(value: o.code, child: Text(o.label, overflow: TextOverflow.ellipsis))).toList(),
                  onChanged: (v) => setS(() => status = v ?? 'PENDING'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: notesCtrl,
                  maxLines: 2,
                  style: TextStyle(color: c.textPrimary),
                  decoration: xpInputDecoration(c, 'HR / Manager Notes'),
                ),
              ],
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('Cancel')),
              ElevatedButton(
                onPressed: () => Navigator.pop(ctx, true),
                style: ElevatedButton.styleFrom(
                    backgroundColor: XpPalette.primary,
                    foregroundColor: Colors.white),
                child: const Text('Save Override'),
              ),
            ],
          );
        },
      ),
    );
    if (ok != true) return;
    final pct = double.tryParse(pctCtrl.text.trim());
    try {
      await ref.read(leaderboardXpProvider.notifier).updateAppraisalProposal(
            proposalId: prop['id'].toString(),
            approvedIncrementPct: pct,
            status: status,
            notes: notesCtrl.text.trim(),
          );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Merit proposal updated.')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Update failed: $e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = XpThemeColors.of(context);
    final state = ref.watch(leaderboardXpProvider);
    final notifier = ref.read(leaderboardXpProvider.notifier);

    _hydrateWeightsIfNeeded(state.appraisalKpiConfig);
    final cycles = state.appraisalCycles;
    final detail = state.activeCycleDetail;
    final cycle = Map<String, dynamic>.from((detail['cycle'] as Map?) ?? {});
    final proposals = (detail['proposals'] as List? ?? [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    final cycleId = cycle['id']?.toString();
    final cycleStatus = (cycle['status']?.toString() ?? 'NONE').toUpperCase();

    final pad = MediaQuery.sizeOf(context).width < 680 ? 12.0 : 18.0;
    return SingleChildScrollView(
      padding: EdgeInsets.all(pad),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          XpResponsiveKpiGrid(
            desktopCols: 5,
            tabletCols: 3,
            mobileCols: 2,
            cardHeight: 82,
            children: [
              XpKpiCard(
                label: 'Evaluated Staff',
                value: '${cycle['total_employees_evaluated'] ?? 0}',
                subText: cycles.isEmpty ? 'Run simulation' : 'Active Cycle',
                icon: Icons.groups_rounded,
                accentColor: XpPalette.primary,
              ),
              XpKpiCard(
                label: 'Current Monthly Payroll',
                value:
                    '₹${formatXpNumber(cycle['total_monthly_payroll_before'] as num?)}',
                icon: Icons.account_balance_wallet_rounded,
                accentColor: XpPalette.indigo,
              ),
              XpKpiCard(
                label: 'Monthly Increment Delta',
                value:
                    '₹${formatXpNumber(cycle['total_monthly_increment_amount'] as num?)}',
                subText: 'Merit budget impact',
                icon: Icons.trending_up_rounded,
                accentColor: XpPalette.emerald,
              ),
              XpKpiCard(
                label: 'Avg Merit Hike %',
                value: '${cycle['avg_increment_pct'] ?? 0}%',
                icon: Icons.percent_rounded,
                accentColor: XpPalette.amber,
              ),
              XpKpiCard(
                label: 'Cycle Status',
                value: cycleStatus == 'NONE' ? 'READY' : cycleStatus,
                subText: cycle['financial_year']?.toString() ?? state.financialYear,
                icon: Icons.verified_rounded,
                accentColor: cycleStatus == 'APPLIED'
                    ? XpPalette.emerald
                    : XpPalette.purple,
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Configuration + Simulation Row
          LayoutBuilder(
            builder: (ctx, cons) {
              final wide = cons.maxWidth >= 1040;
              final weightCard = XpSectionCard(
                title: 'Performance Scoring Weights & Merit Matrix',
                titleIcon: Icons.tune_rounded,
                trailing: Text(
                  'Weight Sum: ${_totalWeight.toStringAsFixed(0)}%',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: (_totalWeight - 100).abs() < 0.1
                        ? XpPalette.emerald
                        : XpPalette.amber,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _weightSlider(c, 'Leaderboard XP & Recognition', _wXp,
                        (v) => setState(() => _wXp = v)),
                    _weightSlider(c, 'Sprint Tasks & Delivery', _wWork,
                        (v) => setState(() => _wWork = v)),
                    _weightSlider(c, 'Attendance & Punctuality', _wAtt,
                        (v) => setState(() => _wAtt = v)),
                    _weightSlider(c, 'Corporate LMS Certifications', _wLms,
                        (v) => setState(() => _wLms = v)),
                    _weightSlider(c, 'SLA & Escalation Handling', _wSla,
                        (v) => setState(() => _wSla = v)),
                    const Divider(height: 18),
                    Wrap(
                      spacing: 10,
                      runSpacing: 8,
                      children: [
                        _tierChip(c, 'Tier S (≥${_tierSMin.toInt()}%)',
                            '${_tierSInc.toStringAsFixed(1)}% Hike', XpPalette.purple),
                        _tierChip(c, 'Tier A (≥${_tierAMin.toInt()}%)',
                            '${_tierAInc.toStringAsFixed(1)}% Hike', XpPalette.emerald),
                        _tierChip(c, 'Tier B (≥${_tierBMin.toInt()}%)',
                            '${_tierBInc.toStringAsFixed(1)}% Hike', XpPalette.primary),
                        _tierChip(c, 'Tier C (<${_tierBMin.toInt()}%)',
                            '${_tierCInc.toStringAsFixed(1)}% Hike', XpPalette.amber),
                      ],
                    ),
                    if (widget.canManage) ...[
                      const SizedBox(height: 12),
                      Align(
                        alignment: Alignment.centerRight,
                        child: OutlinedButton.icon(
                          onPressed: _savingWeights ? null : _saveWeights,
                          icon: _savingWeights
                              ? const SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(strokeWidth: 2))
                              : const Icon(Icons.save_outlined, size: 16),
                          label: const Text('Save KPI Rules & Matrix'),
                        ),
                      ),
                    ],
                  ],
                ),
              );

              final simCard = XpSectionCard(
                title: 'Appraisal Cycle Simulator & Payroll Sync',
                titleIcon: Icons.auto_awesome_rounded,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextField(
                      controller: _cycleNameCtrl,
                      style: TextStyle(color: c.textPrimary, fontSize: 13),
                      decoration: xpInputDecoration(c, 'Appraisal Cycle Name *',
                          prefixIcon: Icons.event_note_rounded),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: XpFilterDropdown<String>(
                            label: 'Workforce Scope',
                            icon: Icons.groups_rounded,
                            value: _scopeFilter,
                            items: const [
                              DropdownMenuItem(
                                  value: 'ALL',
                                  child: Text('All Company & Partner Teams')),
                              DropdownMenuItem(
                                  value: 'COMPANY_STAFF',
                                  child: Text('Company Staff (SHAMIIT HQ)')),
                              DropdownMenuItem(
                                  value: 'PARTNER_TEAM',
                                  child: Text('Partner Organizations')),
                            ],
                            onChanged: (v) =>
                                setState(() => _scopeFilter = v ?? 'ALL'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        if (widget.canManage)
                          ElevatedButton.icon(
                            onPressed: _simulating
                                ? null
                                : () => _simulateCycle(state.financialYear),
                            icon: _simulating
                                ? const SizedBox(
                                    width: 15,
                                    height: 15,
                                    child: CircularProgressIndicator(
                                        strokeWidth: 2, color: Colors.white))
                                : const Icon(Icons.calculate_rounded, size: 16),
                            label: const Text('Simulate Merit Cycle'),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: XpPalette.primary,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 16, vertical: 12),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    if (cycles.isNotEmpty) ...[
                      Text('Recorded Appraisal Cycles:',
                          style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: c.textSecondary)),
                      const SizedBox(height: 6),
                      XpFilterDropdown<String>(
                        label: 'Select Cycle',
                        icon: Icons.history_rounded,
                        value: cycles.any((e) => e['id']?.toString() == cycleId)
                            ? cycleId
                            : cycles.first['id']?.toString(),
                        items: cycles
                            .map((cy) => DropdownMenuItem(
                                  value: cy['id'].toString(),
                                  child: Text(
                                      '${cy['cycle_name']} (${cy['status']})'),
                                ))
                            .toList(),
                        onChanged: (id) {
                          if (id != null) notifier.loadAppraisalCycleDetail(id);
                        },
                      ),
                    ],
                    if (widget.canManage &&
                        cycleId != null &&
                        cycleStatus != 'APPLIED') ...[
                      const SizedBox(height: 16),
                      ElevatedButton.icon(
                        onPressed: _applying
                            ? null
                            : () => _approveAndApply(
                                cycleId, cycle['cycle_name']?.toString() ?? ''),
                        icon: _applying
                            ? const SizedBox(
                                width: 15,
                                height: 15,
                                child: CircularProgressIndicator(
                                    strokeWidth: 2, color: Colors.white))
                            : const Icon(Icons.check_circle_rounded, size: 18),
                        label: const Text(
                            'Approve Cycle & Apply Increments to Payroll'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: XpPalette.emerald,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 18, vertical: 13),
                        ),
                      ),
                    ],
                  ],
                ),
              );

              if (!wide) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [weightCard, const SizedBox(height: 14), simCard],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: weightCard),
                  const SizedBox(width: 14),
                  Expanded(child: simCard),
                ],
              );
            },
          ),
          const SizedBox(height: 16),

          // Staff Merit Review Table
          XpSectionCard(
            title:
                'Workforce Merit Recommendations (${proposals.length} Employees)',
            titleIcon: Icons.table_chart_rounded,
            child: proposals.isEmpty
                ? Padding(
                    padding: const EdgeInsets.symmetric(vertical: 28),
                    child: Center(
                      child: Text(
                        'No merit cycle simulated yet. Click "Simulate Merit Cycle" above to compute employee XP, Sprint Work, Attendance, LMS scores and recommended salary hikes.',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 12.5, color: c.textMuted),
                      ),
                    ),
                  )
                : SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: ResizableDataTable(
                      headingRowColor: WidgetStatePropertyAll(c.paleSurface),
                      columns: const [
                        DataColumn(label: Text('Employee')),
                        DataColumn(label: Text('Scope')),
                        DataColumn(label: Text('XP Score')),
                        DataColumn(label: Text('Work Score')),
                        DataColumn(label: Text('Attendance')),
                        DataColumn(label: Text('LMS')),
                        DataColumn(label: Text('Composite')),
                        DataColumn(label: Text('Tier')),
                        DataColumn(label: Text('Current Gross')),
                        DataColumn(label: Text('Approved Hike')),
                        DataColumn(label: Text('Proposed Gross')),
                        DataColumn(label: Text('Status')),
                        DataColumn(label: Text('Action')),
                      ],
                      rows: proposals.map((p) {
                        final tier = p['performance_tier']?.toString() ?? 'B';
                        final st = p['proposal_status']?.toString() ?? 'PENDING';
                        return DataRow(cells: [
                          DataCell(Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(p['employee_name']?.toString() ?? '',
                                  style: TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 12.5,
                                      color: c.textPrimary)),
                              Text(
                                  '${p['department'] ?? 'Operations'} • ${p['designation'] ?? 'Staff'}',
                                  style: TextStyle(
                                      fontSize: 10.5, color: c.textSecondary)),
                            ],
                          )),
                          DataCell(Text(
                              p['recipient_scope'] == 'PARTNER_TEAM'
                                  ? 'Partner'
                                  : 'Company',
                              style: TextStyle(
                                  fontSize: 11.5, color: c.textSecondary))),
                          DataCell(Text('${p['xp_score'] ?? 0}% (${p['xp_points'] ?? 0} XP)',
                              style: const TextStyle(fontSize: 11.5))),
                          DataCell(Text(
                              '${p['work_score'] ?? 0}% (${p['work_tasks_completed'] ?? 0})',
                              style: const TextStyle(fontSize: 11.5))),
                          DataCell(Text('${p['attendance_rate_pct'] ?? 0}%',
                              style: const TextStyle(fontSize: 11.5))),
                          DataCell(Text(
                              '${p['lms_score'] ?? 0}% (${p['lms_courses_completed'] ?? 0})',
                              style: const TextStyle(fontSize: 11.5))),
                          DataCell(Text('${p['composite_score'] ?? 0}%',
                              style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  color: XpPalette.primary))),
                          DataCell(Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 9, vertical: 3),
                            decoration: BoxDecoration(
                              color: (tier == 'S'
                                      ? XpPalette.purple
                                      : tier == 'A'
                                          ? XpPalette.emerald
                                          : tier == 'B'
                                              ? XpPalette.primary
                                              : XpPalette.amber)
                                  .withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text('Tier $tier',
                                style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                    color: tier == 'S'
                                        ? XpPalette.purple
                                        : tier == 'A'
                                            ? XpPalette.emerald
                                            : tier == 'B'
                                                ? XpPalette.primary
                                                : XpPalette.amber)),
                          )),
                          DataCell(Text(
                              '₹${formatXpNumber(p['current_monthly_gross'] as num?)}')),
                          DataCell(Text(
                              '+${p['approved_increment_pct'] ?? 0}%',
                              style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  color: XpPalette.emerald))),
                          DataCell(Text(
                              '₹${formatXpNumber(p['proposed_monthly_gross'] as num?)}',
                              style: const TextStyle(fontWeight: FontWeight.w800))),
                          DataCell(XpStatusPill(status: st)),
                          DataCell(
                            widget.canManage && st != 'APPLIED'
                                ? TextButton.icon(
                                    onPressed: () => _editProposalDialog(p),
                                    icon: const Icon(Icons.edit_outlined,
                                        size: 14),
                                    label: const Text('Review',
                                        style: TextStyle(fontSize: 11.5)),
                                  )
                                : Text(st == 'APPLIED' ? 'Synced' : '-',
                                    style: TextStyle(
                                        fontSize: 11, color: c.textMuted)),
                          ),
                        ]);
                      }).toList(),
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _weightSlider(
      XpThemeColors c, String label, double val, ValueChanged<double> onChanged) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        children: [
          SizedBox(
            width: 195,
            child: Text(label,
                style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: c.textPrimary)),
          ),
          Expanded(
            child: Slider(
              value: val.clamp(0, 100),
              min: 0,
              max: 100,
              divisions: 20,
              activeColor: XpPalette.primary,
              onChanged: widget.canManage ? onChanged : null,
            ),
          ),
          SizedBox(
            width: 42,
            child: Text('${val.toStringAsFixed(0)}%',
                textAlign: TextAlign.right,
                style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: c.textPrimary)),
          ),
        ],
      ),
    );
  }

  Widget _tierChip(XpThemeColors c, String tier, String hike, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(tier,
              style: TextStyle(
                  fontSize: 10.5, fontWeight: FontWeight.w800, color: color)),
          Text(hike,
              style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: c.textPrimary)),
        ],
      ),
    );
  }
}
