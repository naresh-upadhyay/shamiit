import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shamiit_core/shamiit_core.dart';

class MasterWorkScreen extends StatefulWidget {
  const MasterWorkScreen({super.key});

  @override
  State<MasterWorkScreen> createState() => _MasterWorkScreenState();
}

class _MasterWorkScreenState extends State<MasterWorkScreen> {
  final _api = MasterApiService();
  bool _loading = true;
  List<Map<String, dynamic>> _sprints = [];
  List<Map<String, dynamic>> _items = [];
  String _statusFilter = 'all';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final res = await _api.get('/api/work/overview', query: {
        if (_statusFilter != 'all') 'status': _statusFilter,
      });
      final data = Map<String, dynamic>.from(res['data'] ?? {});
      if (!mounted) return;
      setState(() {
        _sprints = List<Map<String, dynamic>>.from((data['sprints'] as List? ?? []).map((e) => Map<String, dynamic>.from(e)));
        _items = List<Map<String, dynamic>>.from((data['items'] as List? ?? []).map((e) => Map<String, dynamic>.from(e)));
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      showMasterToast(context, e.toString().replaceFirst('Exception: ', ''), isError: true);
    }
  }

  Future<void> _createWorkItem() async {
    final titleCtrl = TextEditingController();
    final descCtrl = TextEditingController();
    String itemType = 'task';
    String priority = 'medium';
    String? sprintId = _sprints.isNotEmpty ? '${_sprints.first['id']}' : null;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          title: const Text('Create Work Assignment Item'),
          content: SizedBox(
            width: 460,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(controller: titleCtrl, decoration: const InputDecoration(labelText: 'Title *', hintText: 'e.g. Provision Apex Partner DNS')),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        value: itemType,
                        decoration: const InputDecoration(labelText: 'Type'),
                        items: const [
                          DropdownMenuItem(value: 'task', child: Text('Task')),
                          DropdownMenuItem(value: 'story', child: Text('Feature Story')),
                          DropdownMenuItem(value: 'bug', child: Text('Bug / Incident')),
                        ],
                        onChanged: (v) => setModalState(() => itemType = v ?? 'task'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        value: priority,
                        decoration: const InputDecoration(labelText: 'Priority'),
                        items: const [
                          DropdownMenuItem(value: 'low', child: Text('Low')),
                          DropdownMenuItem(value: 'medium', child: Text('Medium')),
                          DropdownMenuItem(value: 'high', child: Text('High')),
                          DropdownMenuItem(value: 'critical', child: Text('Critical')),
                        ],
                        onChanged: (v) => setModalState(() => priority = v ?? 'medium'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(controller: descCtrl, maxLines: 2, decoration: const InputDecoration(labelText: 'Acceptance Criteria / Notes')),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Cancel')),
            FilledButton(
              onPressed: () async {
                if (titleCtrl.text.trim().isEmpty) return;
                await _api.post('/api/work/items', {
                  'title': titleCtrl.text.trim(),
                  'description': descCtrl.text.trim(),
                  'item_type': itemType,
                  'priority': priority,
                  'status': 'todo',
                  'story_points': 3,
                  if (sprintId != null) 'sprint_id': sprintId,
                });
                if (ctx.mounted) Navigator.of(ctx).pop();
                if (mounted) {
                  showMasterToast(context, 'Work item added to sprint board');
                  _load();
                }
              },
              child: const Text('Create Item'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _moveStatus(String id, String nextStatus) async {
    await _api.patch('/api/work/items/$id/status', query: {'status': nextStatus});
    if (mounted) _load();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final columns = [
      ('todo', 'To Do'),
      ('in_progress', 'In Progress'),
      ('in_review', 'In Review'),
      ('done', 'Done'),
    ];
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MasterPageHeader(
            eyebrow: 'SPRINT & PARTNER DELIVERY',
            title: 'Company Work Management',
            subtitle: 'Azure-style Sprints, Partner Onboarding Tasks & Engineering Delivery (${_items.length} items).',
            icon: Icons.view_kanban_outlined,
            onRefresh: _load,
            actions: [
              FilledButton.icon(
                onPressed: _createWorkItem,
                icon: const Icon(Icons.add, size: 18),
                label: const Text('+ New Work Item'),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: ['all', 'backlog', 'todo', 'in_progress', 'in_review', 'done'].map((st) {
              return ChoiceChip(
                label: Text(st.replaceAll('_', ' ').toUpperCase()),
                selected: _statusFilter == st,
                onSelected: (_) {
                  setState(() => _statusFilter = st);
                  _load();
                },
              );
            }).toList(),
          ),
          const SizedBox(height: 16),
          if (_loading)
            const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator()))
          else
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: columns.map((col) {
                  final colItems = _items.where((it) => '${it['status']}' == col.$1).toList();
                  return Container(
                    width: 280,
                    margin: const EdgeInsets.only(right: 14),
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: cs.surface,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: cs.outlineVariant.withValues(alpha: 0.45)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(col.$2, style: const TextStyle(fontWeight: FontWeight.w800)),
                            Chip(label: Text('${colItems.length}')),
                          ],
                        ),
                        const SizedBox(height: 10),
                        if (colItems.isEmpty)
                          const Padding(padding: EdgeInsets.symmetric(vertical: 16), child: Text('No items', style: TextStyle(fontSize: 12)))
                        else
                          ...colItems.map((it) {
                            return Card(
                              margin: const EdgeInsets.only(bottom: 10),
                              child: Padding(
                                padding: const EdgeInsets.all(12),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                      children: [
                                        Text('${it['item_key'] ?? ''}', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12, color: cs.primary)),
                                        MasterStatusBadge('${it['priority'] ?? 'medium'}'),
                                      ],
                                    ),
                                    const SizedBox(height: 6),
                                    Text('${it['title'] ?? ''}', style: const TextStyle(fontWeight: FontWeight.w700)),
                                    if ('${it['assignee_name'] ?? ''}'.isNotEmpty) ...[
                                      const SizedBox(height: 4),
                                      Text('Assignee: ${it['assignee_name']}', style: const TextStyle(fontSize: 11)),
                                    ],
                                    const SizedBox(height: 8),
                                    DropdownButton<String>(
                                      value: '${it['status'] ?? 'todo'}',
                                      isExpanded: true,
                                      underline: const SizedBox.shrink(),
                                      items: const [
                                        DropdownMenuItem(value: 'backlog', child: Text('Move: Backlog')),
                                        DropdownMenuItem(value: 'todo', child: Text('Move: To Do')),
                                        DropdownMenuItem(value: 'in_progress', child: Text('Move: In Progress')),
                                        DropdownMenuItem(value: 'in_review', child: Text('Move: In Review')),
                                        DropdownMenuItem(value: 'done', child: Text('Move: Done')),
                                      ],
                                      onChanged: (v) {
                                        if (v != null) _moveStatus('${it['id']}', v);
                                      },
                                    ),
                                  ],
                                ),
                              ),
                            );
                          }),
                      ],
                    ),
                  );
                }).toList(),
              ),
            ),
        ],
      ),
    );
  }
}

class MasterLeaderboardScreen extends ConsumerStatefulWidget {
  const MasterLeaderboardScreen({super.key});

  @override
  ConsumerState<MasterLeaderboardScreen> createState() => _MasterLeaderboardScreenState();
}

class _MasterLeaderboardScreenState extends ConsumerState<MasterLeaderboardScreen> {
  final _api = MasterApiService();
  bool _loading = true;
  List<Map<String, dynamic>> _rankings = [];
  List<Map<String, dynamic>> _badges = [];
  List<Map<String, dynamic>> _events = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final res = await _api.get('/api/leaderboard/overview');
      final data = Map<String, dynamic>.from(res['data'] ?? {});
      if (!mounted) return;
      setState(() {
        _rankings = List<Map<String, dynamic>>.from((data['rankings'] as List? ?? []).map((e) => Map<String, dynamic>.from(e)));
        _badges = List<Map<String, dynamic>>.from((data['badges'] as List? ?? []).map((e) => Map<String, dynamic>.from(e)));
        _events = List<Map<String, dynamic>>.from((data['recent_events'] as List? ?? []).map((e) => Map<String, dynamic>.from(e)));
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      showMasterToast(context, e.toString().replaceFirst('Exception: ', ''), isError: true);
    }
  }

  Future<void> _awardXpDialog() async {
    if (_rankings.isEmpty) return;
    String uid = '${_rankings.first['user_id']}';
    final titleCtrl = TextEditingController(text: 'Partner SLA Excellence');
    final xpCtrl = TextEditingController(text: '100');

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Award Team XP'),
        content: SizedBox(
          width: 400,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                value: uid,
                decoration: const InputDecoration(labelText: 'Team Member'),
                items: _rankings.map((r) => DropdownMenuItem(value: '${r['user_id']}', child: Text('${r['full_name']} (${r['total_xp']} XP)'))).toList(),
                onChanged: (v) => uid = v ?? uid,
              ),
              const SizedBox(height: 10),
              TextField(controller: titleCtrl, decoration: const InputDecoration(labelText: 'Achievement Title *')),
              const SizedBox(height: 10),
              TextField(controller: xpCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'XP Points')),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Cancel')),
          FilledButton(
            onPressed: () async {
              await _api.post('/api/leaderboard/award-xp', {
                'user_id': uid,
                'category': 'partner_milestone',
                'title': titleCtrl.text.trim(),
                'xp_delta': int.tryParse(xpCtrl.text.trim()) ?? 50,
              });
              if (ctx.mounted) Navigator.of(ctx).pop();
              if (mounted) {
                showMasterToast(context, 'Team XP awarded via sp_award_team_xp');
                _load();
              }
            },
            child: const Text('Award XP'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final canManage = ref.watch(masterAuthProvider).hasPermission('master.leaderboard.manage');
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MasterPageHeader(
            eyebrow: 'TEAM RECOGNITION & XP',
            title: 'Company Team Leaderboard',
            subtitle: 'Track partner onboarding velocity, uptime streaks, badges & atomic XP awards.',
            icon: Icons.emoji_events_outlined,
            onRefresh: _load,
            actions: [
              if (canManage)
                FilledButton.icon(
                  onPressed: _awardXpDialog,
                  icon: const Icon(Icons.bolt, size: 18),
                  label: const Text('+ Award XP'),
                ),
            ],
          ),
          const SizedBox(height: 16),
          if (_loading)
            const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator()))
          else ...[
            MasterSectionCard(
              title: 'Company Team Rankings',
              child: Column(
                children: _rankings.asMap().entries.map((entry) {
                  final rank = entry.key + 1;
                  final r = entry.value;
                  return ListTile(
                    leading: CircleAvatar(child: Text('#$rank', style: const TextStyle(fontWeight: FontWeight.w800))),
                    title: Row(
                      children: [
                        Flexible(
                          child: Text(
                            '${r['full_name']} • ${r['level_name'] ?? 'Partner Ops'}',
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                        const SizedBox(width: 6),
                        const Icon(Icons.workspace_premium, size: 16, color: Color(0xFFF59E0B)),
                      ],
                    ),
                    subtitle: Text('${r['designation'] ?? ''} • Streak ${r['streak_days'] ?? 0} days'),
                    trailing: Text('${r['total_xp']} XP', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                  );
                }).toList(),
              ),
            ),
            const SizedBox(height: 16),
            LayoutBuilder(
              builder: (context, constraints) {
                final wide = constraints.maxWidth >= 820;
                final badgesCard = MasterSectionCard(
                  title: 'Achievement Badges (${_badges.length})',
                  child: Column(
                    children: _badges.map((b) {
                      return ListTile(
                        leading: const CircleAvatar(
                          radius: 16,
                          child: Icon(Icons.emoji_events_outlined, size: 18),
                        ),
                        title: Text('${b['title']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                        subtitle: Text('${b['description'] ?? ''}'),
                        trailing: Text('+${b['xp_reward']} XP', style: const TextStyle(fontWeight: FontWeight.w700)),
                      );
                    }).toList(),
                  ),
                );
                final eventsCard = MasterSectionCard(
                  title: 'Recent XP Ledger',
                  child: Column(
                    children: _events.map((e) {
                      return ListTile(
                        dense: true,
                        leading: const Icon(Icons.bolt, color: Colors.amber),
                        title: Text('${e['recipient_name']}: ${e['title']}'),
                        subtitle: Text('${e['category']}'),
                        trailing: Text('+${e['xp_delta']} XP', style: const TextStyle(fontWeight: FontWeight.w700)),
                      );
                    }).toList(),
                  ),
                );
                if (wide) {
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: badgesCard),
                      const SizedBox(width: 16),
                      Expanded(child: eventsCard),
                    ],
                  );
                }
                return Column(children: [badgesCard, const SizedBox(height: 16), eventsCard]);
              },
            ),
          ],
        ],
      ),
    );
  }
}
