import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:shamiit_core/shamiit_core.dart';

class MasterTicketsScreen extends StatefulWidget {
  const MasterTicketsScreen({super.key});

  @override
  State<MasterTicketsScreen> createState() => _MasterTicketsScreenState();
}

class _MasterTicketsScreenState extends State<MasterTicketsScreen> {
  final _api = MasterApiService();
  bool _loading = true;
  List<Map<String, dynamic>> _tickets = [];
  List<Map<String, dynamic>> _messages = [];
  Map<String, dynamic>? _selected;
  final _replyCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _replyCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final res = await _api.get('/api/tickets');
      final rows = List<Map<String, dynamic>>.from((res['data'] as List? ?? []).map((e) => Map<String, dynamic>.from(e)));
      if (!mounted) return;
      setState(() {
        _tickets = rows;
        if (rows.isNotEmpty) {
          _selected ??= rows.first;
        }
        _loading = false;
      });
      if (_selected != null) _loadMessages('${_selected!['id']}');
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      showMasterToast(context, e.toString().replaceFirst('Exception: ', ''), isError: true);
    }
  }

  Future<void> _loadMessages(String ticketId) async {
    final res = await _api.get('/api/tickets/$ticketId/messages');
    if (!mounted) return;
    setState(() {
      _messages = List<Map<String, dynamic>>.from((res['data'] as List? ?? []).map((e) => Map<String, dynamic>.from(e)));
    });
  }

  Future<void> _newTicket() async {
    final subjCtrl = TextEditingController();
    final descCtrl = TextEditingController();
    String pri = 'High';
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('New IT / Partner Escalation Ticket'),
        content: SizedBox(
          width: 440,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: subjCtrl, decoration: const InputDecoration(labelText: 'Subject *')),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                value: pri,
                decoration: const InputDecoration(labelText: 'Priority'),
                items: const [
                  DropdownMenuItem(value: 'Low', child: Text('Low')),
                  DropdownMenuItem(value: 'Medium', child: Text('Medium')),
                  DropdownMenuItem(value: 'High', child: Text('High')),
                  DropdownMenuItem(value: 'Critical', child: Text('Critical')),
                ],
                onChanged: (v) => pri = v ?? 'High',
              ),
              const SizedBox(height: 10),
              TextField(controller: descCtrl, maxLines: 3, decoration: const InputDecoration(labelText: 'Description')),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Cancel')),
          FilledButton(
            onPressed: () async {
              if (subjCtrl.text.trim().isEmpty) return;
              await _api.post('/api/tickets', {
                'subject': subjCtrl.text.trim(),
                'description': descCtrl.text.trim(),
                'priority': pri,
                'category': 'Partner Operations',
              });
              if (ctx.mounted) Navigator.of(ctx).pop();
              if (mounted) _load();
            },
            child: const Text('Create Ticket'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MasterPageHeader(
            eyebrow: 'PARTNER HELPDESK',
            title: 'IT Support & Escalation Tickets',
            subtitle: 'Track SLA-bound partner infrastructure issues & internal escalations.',
            icon: Icons.confirmation_number_outlined,
            onRefresh: _load,
            actions: [
              FilledButton.icon(
                onPressed: _newTicket,
                icon: const Icon(Icons.add, size: 18),
                label: const Text('+ New Ticket'),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : LayoutBuilder(
                    builder: (context, c) {
                      final wide = c.maxWidth >= 820;
                      final listCard = MasterSectionCard(
                        title: 'Tickets (${_tickets.length})',
                        child: _tickets.isEmpty
                            ? const Text('No support tickets logged.')
                            : Column(
                                children: _tickets.map((t) {
                                  final sel = _selected != null && '${_selected!['id']}' == '${t['id']}';
                                  return ListTile(
                                    selected: sel,
                                    title: Text('${t['ticket_number']} • ${t['subject']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                                    subtitle: Text('${t['priority']} • ${t['partner_name'] ?? 'Internal'}'),
                                    trailing: MasterStatusBadge('${t['status'] ?? 'open'}'),
                                    onTap: () {
                                      setState(() => _selected = t);
                                      _loadMessages('${t['id']}');
                                    },
                                  );
                                }).toList(),
                              ),
                      );
                      final detailCard = MasterSectionCard(
                        title: _selected != null ? '${_selected!['ticket_number']} — ${_selected!['subject']}' : 'Ticket Thread',
                        child: _selected == null
                            ? const Text('Select a ticket to inspect replies.')
                            : Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('${_selected!['description'] ?? ''}'),
                                  const Divider(height: 20),
                                  SizedBox(
                                    height: 240,
                                    child: ListView(
                                      children: _messages.map((m) {
                                        return ListTile(
                                          dense: true,
                                          title: Text('${m['sender_name']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                                          subtitle: Text('${m['content']}'),
                                        );
                                      }).toList(),
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  Row(
                                    children: [
                                      Expanded(
                                        child: TextField(controller: _replyCtrl, decoration: const InputDecoration(hintText: 'Write reply...')),
                                      ),
                                      const SizedBox(width: 8),
                                      FilledButton(
                                        onPressed: () async {
                                          if (_replyCtrl.text.trim().isEmpty) return;
                                          await _api.post('/api/tickets/${_selected!['id']}/reply', {'content': _replyCtrl.text.trim()});
                                          _replyCtrl.clear();
                                          _loadMessages('${_selected!['id']}');
                                        },
                                        child: const Text('Reply'),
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
                            Expanded(flex: 5, child: SingleChildScrollView(child: listCard)),
                            const SizedBox(width: 16),
                            Expanded(flex: 6, child: SingleChildScrollView(child: detailCard)),
                          ],
                        );
                      }
                      return SingleChildScrollView(child: Column(children: [listCard, const SizedBox(height: 16), detailCard]));
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class MasterContactQueriesScreen extends StatefulWidget {
  const MasterContactQueriesScreen({super.key});

  @override
  State<MasterContactQueriesScreen> createState() => _MasterContactQueriesScreenState();
}

class _MasterContactQueriesScreenState extends State<MasterContactQueriesScreen> {
  final _api = MasterApiService();
  bool _loading = true;
  List<Map<String, dynamic>> _rows = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final res = await _api.get('/api/contact-queries');
      if (!mounted) return;
      setState(() {
        _rows = List<Map<String, dynamic>>.from((res['data'] as List? ?? []).map((e) => Map<String, dynamic>.from(e)));
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      showMasterToast(context, e.toString().replaceFirst('Exception: ', ''), isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MasterPageHeader(
            eyebrow: 'PUBLIC INBOUND LEADS',
            title: 'Website Partnership Inquiries',
            subtitle: 'Inbound partner leads submitted from SHAMIIT public homepage.',
            icon: Icons.contact_mail_outlined,
            onRefresh: _load,
          ),
          const SizedBox(height: 16),
          MasterSectionCard(
            title: 'Queries (${_rows.length})',
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _rows.isEmpty
                    ? const Text('No website inquiries recorded yet.')
                    : SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: DataTable(
                          columns: const [
                            DataColumn(label: Text('Name')),
                            DataColumn(label: Text('Email')),
                            DataColumn(label: Text('Company')),
                            DataColumn(label: Text('Type')),
                            DataColumn(label: Text('Message')),
                            DataColumn(label: Text('Status')),
                          ],
                          rows: _rows.map((r) {
                            return DataRow(cells: [
                              DataCell(Text('${r['full_name'] ?? ''}', style: const TextStyle(fontWeight: FontWeight.w700))),
                              DataCell(Text('${r['email'] ?? ''}')),
                              DataCell(Text('${r['company_name'] ?? ''}')),
                              DataCell(Text('${r['inquiry_type'] ?? ''}')),
                              DataCell(SizedBox(width: 240, child: Text('${r['message'] ?? ''}', maxLines: 2, overflow: TextOverflow.ellipsis))),
                              DataCell(MasterStatusBadge('${r['status'] ?? 'new'}')),
                            ]);
                          }).toList(),
                        ),
                      ),
          ),
        ],
      ),
    );
  }
}

class MasterAnnouncementsScreen extends StatefulWidget {
  const MasterAnnouncementsScreen({super.key});

  @override
  State<MasterAnnouncementsScreen> createState() => _MasterAnnouncementsScreenState();
}

class _MasterAnnouncementsScreenState extends State<MasterAnnouncementsScreen> {
  final _api = MasterApiService();
  bool _loading = true;
  List<Map<String, dynamic>> _rows = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final res = await _api.get('/api/announcements');
      if (!mounted) return;
      setState(() {
        _rows = List<Map<String, dynamic>>.from((res['data'] as List? ?? []).map((e) => Map<String, dynamic>.from(e)));
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      showMasterToast(context, e.toString().replaceFirst('Exception: ', ''), isError: true);
    }
  }

  Future<void> _publishDialog() async {
    final titleCtrl = TextEditingController();
    final bodyCtrl = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Publish Partner / Company Announcement'),
        content: SizedBox(
          width: 440,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: titleCtrl, decoration: const InputDecoration(labelText: 'Title *')),
              const SizedBox(height: 10),
              TextField(controller: bodyCtrl, maxLines: 3, decoration: const InputDecoration(labelText: 'Message *')),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Cancel')),
          FilledButton(
            onPressed: () async {
              if (titleCtrl.text.trim().isEmpty || bodyCtrl.text.trim().isEmpty) return;
              await _api.post('/api/announcements', {
                'title': titleCtrl.text.trim(),
                'body': bodyCtrl.text.trim(),
                'category': 'partner_release',
                'priority': 'high',
              });
              if (ctx.mounted) Navigator.of(ctx).pop();
              if (mounted) _load();
            },
            child: const Text('Publish'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MasterPageHeader(
            eyebrow: 'BROADCAST COMMS',
            title: 'Company & Partner Announcements',
            subtitle: 'Publish release notes, maintenance windows & partner policy updates.',
            icon: Icons.campaign_outlined,
            onRefresh: _load,
            actions: [
              FilledButton.icon(onPressed: _publishDialog, icon: const Icon(Icons.add, size: 18), label: const Text('+ Publish')),
            ],
          ),
          const SizedBox(height: 16),
          MasterSectionCard(
            title: 'Bulletins (${_rows.length})',
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _rows.isEmpty
                    ? const Text('No announcements yet.')
                    : Column(
                        children: _rows.map((r) {
                          return ListTile(
                            leading: const Icon(Icons.campaign_outlined),
                            title: Text('${r['title']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                            subtitle: Text('${r['body']}'),
                            trailing: MasterStatusBadge('${r['priority'] ?? 'normal'}'),
                          );
                        }).toList(),
                      ),
          ),
        ],
      ),
    );
  }
}

class MasterNotificationsScreen extends StatefulWidget {
  const MasterNotificationsScreen({super.key});

  @override
  State<MasterNotificationsScreen> createState() => _MasterNotificationsScreenState();
}

class _MasterNotificationsScreenState extends State<MasterNotificationsScreen> {
  final _api = MasterApiService();
  bool _loading = true;
  List<Map<String, dynamic>> _rows = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final res = await _api.get('/api/notifications');
      if (!mounted) return;
      setState(() {
        _rows = List<Map<String, dynamic>>.from((res['data'] as List? ?? []).map((e) => Map<String, dynamic>.from(e)));
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      showMasterToast(context, e.toString().replaceFirst('Exception: ', ''), isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MasterPageHeader(
            eyebrow: 'ALERTS FEED',
            title: 'System Alerts & Notifications',
            subtitle: 'Operational alerts, invoice payments & partner quota notifications.',
            icon: Icons.notifications_outlined,
            onRefresh: _load,
          ),
          const SizedBox(height: 16),
          MasterSectionCard(
            title: 'Notifications (${_rows.length})',
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _rows.isEmpty
                    ? const Text('You are all caught up.')
                    : Column(
                        children: _rows.map((r) {
                          final read = r['is_read'] == true;
                          return ListTile(
                            leading: Icon(read ? Icons.mark_email_read_outlined : Icons.notifications_active_outlined),
                            title: Text('${r['title']}', style: TextStyle(fontWeight: read ? FontWeight.w500 : FontWeight.w800)),
                            subtitle: Text('${r['body'] ?? ''}'),
                            trailing: read
                                ? const Text('Read')
                                : TextButton(
                                    onPressed: () async {
                                      await _api.post('/api/notifications/${r['id']}/read', {});
                                      if (mounted) _load();
                                    },
                                    child: const Text('Mark Read'),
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

class MasterUsersScreen extends StatefulWidget {
  const MasterUsersScreen({super.key});

  @override
  State<MasterUsersScreen> createState() => _MasterUsersScreenState();
}

class _MasterUsersScreenState extends State<MasterUsersScreen> {
  final _api = MasterApiService();
  bool _loading = true;
  List<Map<String, dynamic>> _users = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final res = await _api.get('/api/users');
      if (!mounted) return;
      setState(() {
        _users = List<Map<String, dynamic>>.from((res['data'] as List? ?? []).map((e) => Map<String, dynamic>.from(e)));
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      showMasterToast(context, e.toString().replaceFirst('Exception: ', ''), isError: true);
    }
  }

  Future<void> _addUserDialog() async {
    final nameCtrl = TextEditingController();
    final emailCtrl = TextEditingController();
    final passCtrl = TextEditingController();
    final deptCtrl = TextEditingController(text: 'Partner Success');
    final desigCtrl = TextEditingController(text: 'Partner Manager');
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Invite SHAMIIT Company Team Member'),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'Full Name *')),
              const SizedBox(height: 10),
              TextField(controller: emailCtrl, decoration: const InputDecoration(labelText: 'Work Email *')),
              const SizedBox(height: 10),
              TextField(controller: passCtrl, obscureText: true, decoration: const InputDecoration(labelText: 'Temporary Password *')),
              const SizedBox(height: 10),
              TextField(controller: deptCtrl, decoration: const InputDecoration(labelText: 'Department')),
              const SizedBox(height: 10),
              TextField(controller: desigCtrl, decoration: const InputDecoration(labelText: 'Designation')),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Cancel')),
          FilledButton(
            onPressed: () async {
              if (nameCtrl.text.trim().isEmpty || emailCtrl.text.trim().isEmpty || passCtrl.text.length < 8) return;
              await _api.post('/api/users', {
                'full_name': nameCtrl.text.trim(),
                'email': emailCtrl.text.trim(),
                'password': passCtrl.text,
                'department': deptCtrl.text.trim(),
                'designation': desigCtrl.text.trim(),
              });
              if (ctx.mounted) Navigator.of(ctx).pop();
              if (mounted) {
                showMasterToast(context, 'Team member provisioned');
                _load();
              }
            },
            child: const Text('Create User'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MasterPageHeader(
            eyebrow: 'IDENTITY & ACCESS',
            title: 'Company Team & Staff',
            subtitle: 'SHAMIIT corporate operators with RBAC permissions across Partner control plane.',
            icon: Icons.badge_outlined,
            onRefresh: _load,
            actions: [
              FilledButton.icon(onPressed: _addUserDialog, icon: const Icon(Icons.person_add_outlined, size: 18), label: const Text('+ Add Team User')),
            ],
          ),
          const SizedBox(height: 16),
          MasterSectionCard(
            title: 'Company Operators (${_users.length})',
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: DataTable(
                      columns: const [
                        DataColumn(label: Text('Code')),
                        DataColumn(label: Text('Name')),
                        DataColumn(label: Text('Email')),
                        DataColumn(label: Text('Role')),
                        DataColumn(label: Text('Department')),
                        DataColumn(label: Text('2FA')),
                        DataColumn(label: Text('Status')),
                      ],
                      rows: _users.map((u) {
                        return DataRow(cells: [
                          DataCell(Text('${u['employee_code'] ?? ''}', style: const TextStyle(fontWeight: FontWeight.w700))),
                          DataCell(Text('${u['full_name'] ?? ''}')),
                          DataCell(Text('${u['email'] ?? ''}')),
                          DataCell(Text('${u['role_name'] ?? ''}')),
                          DataCell(Text('${u['department'] ?? ''}')),
                          DataCell(Text(u['mfa_enabled'] == true ? 'Enabled' : 'Off')),
                          DataCell(MasterStatusBadge('${u['status'] ?? 'active'}')),
                        ]);
                      }).toList(),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class MasterRolesScreen extends StatefulWidget {
  const MasterRolesScreen({super.key});

  @override
  State<MasterRolesScreen> createState() => _MasterRolesScreenState();
}

class _MasterRolesScreenState extends State<MasterRolesScreen> {
  final _api = MasterApiService();
  bool _loading = true;
  List<Map<String, dynamic>> _roles = [];
  List<Map<String, dynamic>> _perms = [];
  Map<String, Set<String>> _grantsByRole = {};
  String? _selectedRoleId;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final res = await _api.get('/api/roles');
      final data = Map<String, dynamic>.from(res['data'] ?? {});
      final roles = List<Map<String, dynamic>>.from((data['roles'] as List? ?? []).map((e) => Map<String, dynamic>.from(e)));
      final perms = List<Map<String, dynamic>>.from((data['permissions'] as List? ?? []).map((e) => Map<String, dynamic>.from(e)));
      final grants = List<Map<String, dynamic>>.from((data['grants'] as List? ?? []).map((e) => Map<String, dynamic>.from(e)));
      final map = <String, Set<String>>{};
      for (final g in grants) {
        map.putIfAbsent('${g['role_id']}', () => <String>{}).add('${g['permission_key']}');
      }
      if (!mounted) return;
      setState(() {
        _roles = roles;
        _perms = perms;
        _grantsByRole = map;
        _selectedRoleId ??= roles.isNotEmpty ? '${roles.first['id']}' : null;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      showMasterToast(context, e.toString().replaceFirst('Exception: ', ''), isError: true);
    }
  }

  Future<void> _saveMatrix() async {
    if (_selectedRoleId == null) return;
    final keys = (_grantsByRole[_selectedRoleId!] ?? <String>{}).toList();
    await _api.put('/api/roles/$_selectedRoleId/permissions', {'permission_keys': keys});
    if (!mounted) return;
    showMasterToast(context, 'RBAC permission matrix updated');
  }

  @override
  Widget build(BuildContext context) {
    final activeGrants = _selectedRoleId == null ? <String>{} : (_grantsByRole[_selectedRoleId!] ?? <String>{});
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MasterPageHeader(
            eyebrow: 'ZERO-TRUST GOVERNANCE',
            title: 'Roles & Permission Matrix',
            subtitle: 'Fine-grained master RBAC capabilities for Owners, Partner Ops, Finance & SRE.',
            icon: Icons.admin_panel_settings_outlined,
            onRefresh: _load,
            actions: [
              FilledButton.icon(onPressed: _saveMatrix, icon: const Icon(Icons.save_outlined, size: 18), label: const Text('Save Role Matrix')),
            ],
          ),
          const SizedBox(height: 16),
          if (_loading)
            const Center(child: CircularProgressIndicator())
          else
            MasterSectionCard(
              title: 'Select Role to Edit Grants',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: _roles.map((r) {
                      return ChoiceChip(
                        label: Text('${r['name']} (L${r['hierarchy_level']})'),
                        selected: '${r['id']}' == _selectedRoleId,
                        onSelected: (_) => setState(() => _selectedRoleId = '${r['id']}'),
                      );
                    }).toList(),
                  ),
                  const Divider(height: 24),
                  ..._perms.map((p) {
                    final key = '${p['key']}';
                    final granted = activeGrants.contains(key);
                    return CheckboxListTile(
                      dense: true,
                      value: granted,
                      title: Text('${p['label']} ($key)', style: const TextStyle(fontWeight: FontWeight.w600)),
                      subtitle: Text('${p['module']} • ${p['description'] ?? ''}'),
                      onChanged: (v) {
                        if (_selectedRoleId == null) return;
                        setState(() {
                          final set = _grantsByRole.putIfAbsent(_selectedRoleId!, () => <String>{});
                          if (v == true) {
                            set.add(key);
                          } else {
                            set.remove(key);
                          }
                        });
                      },
                    );
                  }),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class MasterHrScreen extends StatefulWidget {
  const MasterHrScreen({super.key});

  @override
  State<MasterHrScreen> createState() => _MasterHrScreenState();
}

class _MasterHrScreenState extends State<MasterHrScreen> {
  final _api = MasterApiService();
  bool _loading = true;
  List<Map<String, dynamic>> _employees = [];
  List<Map<String, dynamic>> _jobs = [];
  List<Map<String, dynamic>> _policies = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final res = await _api.get('/api/hr/overview');
      final data = Map<String, dynamic>.from(res['data'] ?? {});
      if (!mounted) return;
      setState(() {
        _employees = List<Map<String, dynamic>>.from((data['employees'] as List? ?? []).map((e) => Map<String, dynamic>.from(e)));
        _jobs = List<Map<String, dynamic>>.from((data['jobs'] as List? ?? []).map((e) => Map<String, dynamic>.from(e)));
        _policies = List<Map<String, dynamic>>.from((data['policies'] as List? ?? []).map((e) => Map<String, dynamic>.from(e)));
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      showMasterToast(context, e.toString().replaceFirst('Exception: ', ''), isError: true);
    }
  }

  Future<void> _addEmployeeDialog() async {
    final nameCtrl = TextEditingController();
    final emailCtrl = TextEditingController();
    final deptCtrl = TextEditingController(text: 'Partner Engineering');
    final desigCtrl = TextEditingController(text: 'Solutions Architect');
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Add Company Employee'),
        content: SizedBox(
          width: 400,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'Full Name *')),
              const SizedBox(height: 10),
              TextField(controller: emailCtrl, decoration: const InputDecoration(labelText: 'Company Email *')),
              const SizedBox(height: 10),
              TextField(controller: deptCtrl, decoration: const InputDecoration(labelText: 'Department')),
              const SizedBox(height: 10),
              TextField(controller: desigCtrl, decoration: const InputDecoration(labelText: 'Designation')),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Cancel')),
          FilledButton(
            onPressed: () async {
              if (nameCtrl.text.trim().isEmpty || emailCtrl.text.trim().isEmpty) return;
              await _api.post('/api/hr/employees', {
                'full_name': nameCtrl.text.trim(),
                'email': emailCtrl.text.trim(),
                'department': deptCtrl.text.trim(),
                'designation': desigCtrl.text.trim(),
              });
              if (ctx.mounted) Navigator.of(ctx).pop();
              if (mounted) _load();
            },
            child: const Text('Add Employee'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
            child: MasterPageHeader(
              eyebrow: 'SHAMIIT PEOPLE OPS',
              title: 'Company HR Operations',
              subtitle: 'Internal staff directory, active hiring requisitions & company policies.',
              icon: Icons.groups_outlined,
              onRefresh: _load,
              actions: [
                FilledButton.icon(onPressed: _addEmployeeDialog, icon: const Icon(Icons.add, size: 18), label: const Text('+ Add Employee')),
              ],
            ),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 20),
            child: TabBar(tabs: [
              Tab(text: 'Company Staff'),
              Tab(text: 'Open Jobs'),
              Tab(text: 'HR & Security Policies'),
            ]),
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : TabBarView(
                    children: [
                      SingleChildScrollView(
                        padding: const EdgeInsets.all(20),
                        child: MasterSectionCard(
                          title: 'Staff (${_employees.length})',
                          child: Column(
                            children: _employees.map((e) {
                              return ListTile(
                                leading: const Icon(Icons.person_outline),
                                title: Text('${e['employee_code']} • ${e['full_name']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                                subtitle: Text('${e['designation']} • ${e['department']} • ${e['email']}'),
                                trailing: MasterStatusBadge('${e['status'] ?? 'active'}'),
                              );
                            }).toList(),
                          ),
                        ),
                      ),
                      SingleChildScrollView(
                        padding: const EdgeInsets.all(20),
                        child: MasterSectionCard(
                          title: 'Hiring Requisitions (${_jobs.length})',
                          child: _jobs.isEmpty
                              ? const Text('No active job postings.')
                              : Column(
                                  children: _jobs.map((j) {
                                    return ListTile(
                                      title: Text('${j['title']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                                      subtitle: Text('${j['department']} • ${j['location']} (${j['openings']} openings)'),
                                      trailing: MasterStatusBadge('${j['status'] ?? 'open'}'),
                                    );
                                  }).toList(),
                                ),
                        ),
                      ),
                      SingleChildScrollView(
                        padding: const EdgeInsets.all(20),
                        child: MasterSectionCard(
                          title: 'Policies (${_policies.length})',
                          child: _policies.isEmpty
                              ? const Text('No HR policies published.')
                              : Column(
                                  children: _policies.map((p) {
                                    return ListTile(
                                      title: Text('${p['title']} (v${p['version']})', style: const TextStyle(fontWeight: FontWeight.w700)),
                                      subtitle: Text('${p['category']} • ${p['summary'] ?? ''}'),
                                    );
                                  }).toList(),
                                ),
                        ),
                      ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

class MasterAuditLogsScreen extends StatefulWidget {
  const MasterAuditLogsScreen({super.key});

  @override
  State<MasterAuditLogsScreen> createState() => _MasterAuditLogsScreenState();
}

class _MasterAuditLogsScreenState extends State<MasterAuditLogsScreen> {
  final _api = MasterApiService();
  bool _loading = true;
  List<Map<String, dynamic>> _logs = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final res = await _api.get('/api/audit-logs', query: {'limit': 100});
      if (!mounted) return;
      setState(() {
        _logs = List<Map<String, dynamic>>.from((res['data'] as List? ?? []).map((e) => Map<String, dynamic>.from(e)));
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      showMasterToast(context, e.toString().replaceFirst('Exception: ', ''), isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MasterPageHeader(
            eyebrow: 'COMPLIANCE TRAIL',
            title: 'Immutable Audit Logs',
            subtitle: 'Every owner action, partner status transition, key rotation & RBAC change.',
            icon: Icons.policy_outlined,
            onRefresh: _load,
          ),
          const SizedBox(height: 16),
          MasterSectionCard(
            title: 'Recent Events (${_logs.length})',
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: DataTable(
                      columns: const [
                        DataColumn(label: Text('Actor')),
                        DataColumn(label: Text('Action')),
                        DataColumn(label: Text('Resource')),
                        DataColumn(label: Text('Severity')),
                        DataColumn(label: Text('IP')),
                      ],
                      rows: _logs.map((l) {
                        return DataRow(cells: [
                          DataCell(Text('${l['actor_email'] ?? 'system'}')),
                          DataCell(Text('${l['action'] ?? ''}', style: const TextStyle(fontWeight: FontWeight.w700))),
                          DataCell(Text('${l['resource_type'] ?? ''} (${l['resource_id'] ?? '-'})')),
                          DataCell(MasterStatusBadge('${l['severity'] ?? 'info'}')),
                          DataCell(Text('${l['ip_address'] ?? '-'}')),
                        ]);
                      }).toList(),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class MasterVaultScreen extends StatefulWidget {
  const MasterVaultScreen({super.key});

  @override
  State<MasterVaultScreen> createState() => _MasterVaultScreenState();
}

class _MasterVaultScreenState extends State<MasterVaultScreen> {
  final _api = MasterApiService();
  bool _loading = true;
  List<Map<String, dynamic>> _secrets = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final res = await _api.get('/api/vault');
      if (!mounted) return;
      setState(() {
        _secrets = List<Map<String, dynamic>>.from((res['data'] as List? ?? []).map((e) => Map<String, dynamic>.from(e)));
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      showMasterToast(context, e.toString().replaceFirst('Exception: ', ''), isError: true);
    }
  }

  Future<void> _addSecretDialog() async {
    final nameCtrl = TextEditingController();
    final valCtrl = TextEditingController();
    final pathCtrl = TextEditingController(text: 'master/prod');
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Store Encrypted Vault Secret'),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'Secret Name *', hintText: 'e.g. RAZORPAY_MASTER_SECRET')),
              const SizedBox(height: 10),
              TextField(controller: pathCtrl, decoration: const InputDecoration(labelText: 'Vault Path')),
              const SizedBox(height: 10),
              TextField(controller: valCtrl, obscureText: true, decoration: const InputDecoration(labelText: 'Plaintext Value (PGP encrypted at rest) *')),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Cancel')),
          FilledButton(
            onPressed: () async {
              if (nameCtrl.text.trim().isEmpty || valCtrl.text.trim().isEmpty) return;
              await _api.post('/api/vault', {
                'secret_name': nameCtrl.text.trim(),
                'secret_value': valCtrl.text.trim(),
                'secret_path': pathCtrl.text.trim(),
                'secret_type': 'api_key',
                'environment': 'production',
              });
              if (ctx.mounted) Navigator.of(ctx).pop();
              if (mounted) {
                showMasterToast(context, 'Secret encrypted & saved in Vault');
                _load();
              }
            },
            child: const Text('Encrypt & Save'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MasterPageHeader(
            eyebrow: 'PGP ENCRYPTED SECRETS',
            title: 'Encrypted Vault Secrets',
            subtitle: 'Master infrastructure keys encrypted with pgcrypto pgp_sym_encrypt.',
            icon: Icons.vpn_key_outlined,
            onRefresh: _load,
            actions: [
              FilledButton.icon(onPressed: _addSecretDialog, icon: const Icon(Icons.add, size: 18), label: const Text('+ Add Secret')),
            ],
          ),
          const SizedBox(height: 16),
          MasterSectionCard(
            title: 'Stored Secrets (${_secrets.length})',
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _secrets.isEmpty
                    ? const Text('No secrets stored in Vault.')
                    : Column(
                        children: _secrets.map((s) {
                          return ListTile(
                            leading: const Icon(Icons.lock_outline),
                            title: Text('${s['secret_name']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                            subtitle: Text('${s['secret_path']} • ${s['environment']} • Preview: ${s['masked_preview']}'),
                            trailing: MasterStatusBadge(s['is_active'] == true ? 'active' : 'inactive'),
                          );
                        }).toList(),
                      ),
          ),
        ],
      ),
    );
  }
}

class MasterInfraScreen extends StatefulWidget {
  const MasterInfraScreen({super.key});

  @override
  State<MasterInfraScreen> createState() => _MasterInfraScreenState();
}

class _MasterInfraScreenState extends State<MasterInfraScreen> {
  final _api = MasterApiService();
  bool _loading = true;
  Map<String, dynamic> _data = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final res = await _api.get('/api/infra/overview');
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

  @override
  Widget build(BuildContext context) {
    final host = Map<String, dynamic>.from(_data['host'] ?? {});
    final pg = Map<String, dynamic>.from(_data['postgres'] ?? {});
    final rd = Map<String, dynamic>.from(_data['redis'] ?? {});
    final apiStat = Map<String, dynamic>.from(_data['api_metrics'] ?? {});
    final sb = Map<String, dynamic>.from(_data['supabase'] ?? {});
    final series = List<Map<String, dynamic>>.from(
      (_data['latency_series'] as List? ?? []).map((e) => Map<String, dynamic>.from(e)),
    );

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MasterPageHeader(
            eyebrow: 'REAL-TIME TELEMETRY',
            title: 'Master Infra & Supabase Monitor',
            subtitle: 'Live host CPU, RAM, Supabase Postgres, GoTrue Auth, PostgREST, Storage & Redis health.',
            icon: Icons.monitor_heart_outlined,
            isLoading: _loading,
            onRefresh: _load,
          ),
          const SizedBox(height: 16),
          if (_loading)
            const Center(child: CircularProgressIndicator())
          else ...[
            LayoutBuilder(
              builder: (context, constraints) {
                final w = constraints.maxWidth;
                final cols = w >= 1000 ? 4 : (w >= 620 ? 2 : 1);
                final cardW = (w - (cols - 1) * 14) / cols;
                return Wrap(
                  spacing: 14,
                  runSpacing: 14,
                  children: [
                    SizedBox(
                      width: cardW,
                      child: MasterKpiCard(
                        label: 'Supabase Auth (GoTrue)',
                        value: sb['auth_healthy'] == true ? 'ONLINE' : 'DOWN',
                        sublabel: 'Email/Password + JWT Identity',
                        icon: Icons.verified_user_outlined,
                        color: sb['auth_healthy'] == true ? const Color(0xFF10B981) : Colors.red,
                      ),
                    ),
                    SizedBox(
                      width: cardW,
                      child: MasterKpiCard(
                        label: 'Supabase DB (PostgREST)',
                        value: sb['rest_healthy'] == true ? 'ONLINE' : 'DOWN',
                        sublabel: '${pg['total_conns'] ?? 0} conns • DB: ${pg['db_size'] ?? '-'}',
                        icon: Icons.storage_outlined,
                        color: sb['rest_healthy'] == true ? const Color(0xFF0EA5E9) : Colors.red,
                      ),
                    ),
                    SizedBox(
                      width: cardW,
                      child: MasterKpiCard(
                        label: 'Supabase File Storage',
                        value: sb['storage_healthy'] == true ? 'ONLINE' : 'DOWN',
                        sublabel: '${sb['stored_files'] ?? 0} objects • 3 buckets',
                        icon: Icons.cloud_upload_outlined,
                        color: sb['storage_healthy'] == true ? const Color(0xFF8B5CF6) : Colors.red,
                      ),
                    ),
                    SizedBox(
                      width: cardW,
                      child: MasterKpiCard(
                        label: 'Redis & API Host',
                        value: rd['healthy'] == true ? 'ONLINE' : 'DOWN',
                        sublabel: 'CPU ${host['cpu_pct'] ?? 0}% • Mem ${host['memory_pct'] ?? 0}% • Reqs ${apiStat['reqs_24h'] ?? 0}',
                        icon: Icons.memory_outlined,
                        color: const Color(0xFFF59E0B),
                      ),
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: 16),
            LayoutBuilder(
              builder: (context, c) {
                final wide = c.maxWidth >= 860;
                final gauges = MasterSectionCard(
                  title: 'Host & Resource Utilization',
                  subtitle: 'Container host compute & disk headroom',
                  child: Wrap(
                    spacing: 24,
                    runSpacing: 16,
                    alignment: WrapAlignment.spaceEvenly,
                    children: [
                      _UtilRing('CPU Usage', double.tryParse('${host['cpu_pct'] ?? 0}') ?? 0, const Color(0xFF10B981)),
                      _UtilRing('Memory', double.tryParse('${host['memory_pct'] ?? 0}') ?? 0, const Color(0xFF0EA5E9)),
                      _UtilRing('Disk Space', double.tryParse('${host['disk_pct'] ?? 0}') ?? 0, const Color(0xFF8B5CF6)),
                    ],
                  ),
                );
                final chart = MasterSectionCard(
                  title: 'API Request Latency (24h)',
                  subtitle: 'Avg response ms & hourly volume from api_request_logs',
                  child: SizedBox(
                    height: 170,
                    child: series.isEmpty
                        ? const Center(child: Text('Collecting API request telemetry...'))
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
                                    reservedSize: 38,
                                    getTitlesWidget: (v, meta) => Text('${meta.formattedValue}ms', style: const TextStyle(fontSize: 9.5)),
                                  ),
                                ),
                                bottomTitles: AxisTitles(
                                  sideTitles: SideTitles(
                                    showTitles: true,
                                    interval: 1,
                                    reservedSize: 22,
                                    getTitlesWidget: (v, _) {
                                      final i = v.toInt();
                                      if ((v - i).abs() > 0.01 || i < 0 || i >= series.length) return const SizedBox.shrink();
                                      return Text('${series[i]['bucket']}', style: const TextStyle(fontSize: 9.5));
                                    },
                                  ),
                                ),
                              ),
                              lineBarsData: [
                                LineChartBarData(
                                  spots: [
                                    for (int i = 0; i < series.length; i++)
                                      FlSpot(i.toDouble(), ((series[i]['avg_ms'] as num?) ?? 0).toDouble()),
                                  ],
                                  isCurved: true,
                                  color: const Color(0xFF0EA5E9),
                                  barWidth: 2.5,
                                  belowBarData: BarAreaData(show: true, color: const Color(0xFF0EA5E9).withValues(alpha: 0.12)),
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
                      Expanded(flex: 5, child: gauges),
                      const SizedBox(width: 16),
                      Expanded(flex: 6, child: chart),
                    ],
                  );
                }
                return Column(children: [gauges, const SizedBox(height: 16), chart]);
              },
            ),
          ],
        ],
      ),
    );
  }
}

class _UtilRing extends StatelessWidget {
  final String label;
  final double pct;
  final Color color;
  const _UtilRing(this.label, this.pct, this.color);

  @override
  Widget build(BuildContext context) {
    final norm = (pct / 100.0).clamp(0.0, 1.0);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: 78,
          height: 78,
          child: Stack(
            fit: StackFit.expand,
            children: [
              CircularProgressIndicator(
                value: norm,
                strokeWidth: 7,
                backgroundColor: color.withValues(alpha: 0.15),
                valueColor: AlwaysStoppedAnimation(color),
              ),
              Center(
                child: Text('${pct.toStringAsFixed(0)}%', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Text(label, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12)),
      ],
    );
  }
}

class MasterLookupsScreen extends StatefulWidget {
  const MasterLookupsScreen({super.key});

  @override
  State<MasterLookupsScreen> createState() => _MasterLookupsScreenState();
}

class _MasterLookupsScreenState extends State<MasterLookupsScreen> {
  final _api = MasterApiService();
  bool _loading = true;
  List<Map<String, dynamic>> _keys = [];
  List<Map<String, dynamic>> _values = [];
  String? _selectedKeyId;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final res = await _api.get('/api/lookups');
      final data = Map<String, dynamic>.from(res['data'] ?? {});
      final keys = List<Map<String, dynamic>>.from((data['keys'] as List? ?? []).map((e) => Map<String, dynamic>.from(e)));
      final vals = List<Map<String, dynamic>>.from((data['values'] as List? ?? []).map((e) => Map<String, dynamic>.from(e)));
      if (!mounted) return;
      setState(() {
        _keys = keys;
        _values = vals;
        _selectedKeyId ??= keys.isNotEmpty ? '${keys.first['id']}' : null;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      showMasterToast(context, e.toString().replaceFirst('Exception: ', ''), isError: true);
    }
  }

  Future<void> _addLookupValue() async {
    if (_selectedKeyId == null) return;
    final codeCtrl = TextEditingController();
    final labelCtrl = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Add Lookup Value'),
        content: SizedBox(
          width: 380,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: codeCtrl, decoration: const InputDecoration(labelText: 'Code *')),
              const SizedBox(height: 10),
              TextField(controller: labelCtrl, decoration: const InputDecoration(labelText: 'Display Label *')),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Cancel')),
          FilledButton(
            onPressed: () async {
              if (codeCtrl.text.trim().isEmpty || labelCtrl.text.trim().isEmpty) return;
              await _api.post('/api/lookups/values', {
                'lookup_key_id': _selectedKeyId!,
                'code': codeCtrl.text.trim(),
                'label': labelCtrl.text.trim(),
              });
              if (ctx.mounted) Navigator.of(ctx).pop();
              if (mounted) _load();
            },
            child: const Text('Save Value'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _values.where((v) => '${v['lookup_key_id']}' == _selectedKeyId).toList();
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MasterPageHeader(
            eyebrow: 'MASTER TAXONOMY',
            title: 'Master Lookups Registry',
            subtitle: 'Centralized code-label taxonomies across partner tiers, SLA statuses & regions.',
            icon: Icons.list_alt_outlined,
            onRefresh: _load,
            actions: [
              FilledButton.icon(onPressed: _addLookupValue, icon: const Icon(Icons.add, size: 18), label: const Text('+ Add Value')),
            ],
          ),
          const SizedBox(height: 16),
          if (_loading)
            const Center(child: CircularProgressIndicator())
          else
            MasterSectionCard(
              title: 'Lookup Keys & Values',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: _keys.map((k) {
                      return ChoiceChip(
                        label: Text('${k['name']}'),
                        selected: '${k['id']}' == _selectedKeyId,
                        onSelected: (_) => setState(() => _selectedKeyId = '${k['id']}'),
                      );
                    }).toList(),
                  ),
                  const Divider(height: 20),
                  ...filtered.map((v) => ListTile(
                        dense: true,
                        title: Text('${v['label']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                        subtitle: Text('Code: ${v['code']}'),
                        trailing: Text('#${v['sort_order'] ?? 10}'),
                      )),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class MasterConfigScreen extends StatefulWidget {
  const MasterConfigScreen({super.key});

  @override
  State<MasterConfigScreen> createState() => _MasterConfigScreenState();
}

class _MasterConfigScreenState extends State<MasterConfigScreen> {
  final _api = MasterApiService();
  bool _loading = true;
  final _titleCtrl = TextEditingController();
  final _companyCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  bool _enforceMfa = false;
  bool _maintenance = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _companyCtrl.dispose();
    _emailCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final res = await _api.get('/api/config');
      final cfg = Map<String, dynamic>.from(res['data'] ?? {});
      if (!mounted) return;
      setState(() {
        _titleCtrl.text = '${cfg['system_title'] ?? 'SHAMIIT Master Control Plane'}';
        _companyCtrl.text = '${cfg['company_name'] ?? 'SHAMIIT'}';
        _emailCtrl.text = '${cfg['support_email'] ?? 'support@shamiit.com'}';
        _enforceMfa = cfg['enforce_mfa'] == true;
        _maintenance = cfg['maintenance_mode'] == true;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      showMasterToast(context, e.toString().replaceFirst('Exception: ', ''), isError: true);
    }
  }

  Future<void> _save() async {
    await _api.put('/api/config', {
      'system_title': _titleCtrl.text.trim(),
      'company_name': _companyCtrl.text.trim(),
      'support_email': _emailCtrl.text.trim(),
      'enforce_mfa': _enforceMfa,
      'maintenance_mode': _maintenance,
    });
    if (!mounted) return;
    showMasterToast(context, 'Global system configuration saved');
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MasterPageHeader(
            eyebrow: 'GLOBAL SETTINGS',
            title: 'Master System Config',
            subtitle: 'Configure company portal branding, support contacts & security enforcement.',
            icon: Icons.settings_outlined,
            onRefresh: _load,
            actions: [
              FilledButton.icon(onPressed: _save, icon: const Icon(Icons.save_outlined, size: 18), label: const Text('Save Config')),
            ],
          ),
          const SizedBox(height: 16),
          if (_loading)
            const Center(child: CircularProgressIndicator())
          else
            MasterSectionCard(
              title: 'Portal Settings',
              child: Column(
                children: [
                  TextField(controller: _titleCtrl, decoration: const InputDecoration(labelText: 'System Title')),
                  const SizedBox(height: 12),
                  TextField(controller: _companyCtrl, decoration: const InputDecoration(labelText: 'Company Name')),
                  const SizedBox(height: 12),
                  TextField(controller: _emailCtrl, decoration: const InputDecoration(labelText: 'Support Email')),
                  const SizedBox(height: 12),
                  SwitchListTile(
                    value: _enforceMfa,
                    onChanged: (v) => setState(() => _enforceMfa = v),
                    title: const Text('Enforce Mandatory 2FA Across Company Staff'),
                  ),
                  SwitchListTile(
                    value: _maintenance,
                    onChanged: (v) => setState(() => _maintenance = v),
                    title: const Text('Public Portal Maintenance Banner'),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
