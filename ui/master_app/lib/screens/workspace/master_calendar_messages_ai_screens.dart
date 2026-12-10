import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shamiit_core/shamiit_core.dart';

class MasterCalendarScreen extends StatefulWidget {
  const MasterCalendarScreen({super.key});

  @override
  State<MasterCalendarScreen> createState() => _MasterCalendarScreenState();
}

class _MasterCalendarScreenState extends State<MasterCalendarScreen> {
  final _api = MasterApiService();
  bool _loading = true;
  List<Map<String, dynamic>> _events = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final res = await _api.get('/api/calendar/events');
      if (!mounted) return;
      setState(() {
        _events = List<Map<String, dynamic>>.from((res['data'] as List? ?? []).map((e) => Map<String, dynamic>.from(e)));
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      showMasterToast(context, e.toString().replaceFirst('Exception: ', ''), isError: true);
    }
  }

  Future<void> _openCreateDialog() async {
    final titleCtrl = TextEditingController();
    final descCtrl = TextEditingController();
    final locCtrl = TextEditingController(text: 'Google Meet / SHAMIIT HQ');
    String type = 'company_meeting';

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          title: const Text('Schedule Company / Partner Event'),
          content: SizedBox(
            width: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(controller: titleCtrl, decoration: const InputDecoration(labelText: 'Event Title *')),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  value: type,
                  decoration: const InputDecoration(labelText: 'Event Category'),
                  items: const [
                    DropdownMenuItem(value: 'company_meeting', child: Text('Company Meeting')),
                    DropdownMenuItem(value: 'partner_review', child: Text('Partner QBR')),
                    DropdownMenuItem(value: 'release_window', child: Text('Release Window')),
                    DropdownMenuItem(value: 'billing_cutoff', child: Text('Billing Cutoff')),
                  ],
                  onChanged: (v) => setModalState(() => type = v ?? 'company_meeting'),
                ),
                const SizedBox(height: 10),
                TextField(controller: locCtrl, decoration: const InputDecoration(labelText: 'Location / Meeting URL')),
                const SizedBox(height: 10),
                TextField(controller: descCtrl, maxLines: 2, decoration: const InputDecoration(labelText: 'Agenda / Notes')),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Cancel')),
            FilledButton(
              onPressed: () async {
                if (titleCtrl.text.trim().isEmpty) return;
                final now = DateTime.now().toUtc().add(const Duration(hours: 2));
                await _api.post('/api/calendar/events', {
                  'title': titleCtrl.text.trim(),
                  'description': descCtrl.text.trim(),
                  'event_type': type,
                  'location': locCtrl.text.trim(),
                  'start_at': now.toIso8601String(),
                  'end_at': now.add(const Duration(hours: 1)).toIso8601String(),
                });
                if (ctx.mounted) Navigator.of(ctx).pop();
                if (mounted) {
                  showMasterToast(context, 'Event added to SHAMIIT Calendar');
                  _load();
                }
              },
              child: const Text('Create Event'),
            ),
          ],
        ),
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
            eyebrow: 'OPERATIONS SCHEDULE',
            title: 'Universal Company & Partner Calendar',
            subtitle: 'Track partner QBRs, SLA audits, release windows & internal team meetings.',
            icon: Icons.calendar_month_outlined,
            onRefresh: _load,
            actions: [
              FilledButton.icon(
                onPressed: _openCreateDialog,
                icon: const Icon(Icons.add, size: 18),
                label: const Text('+ Schedule Event'),
              ),
            ],
          ),
          const SizedBox(height: 16),
          MasterSectionCard(
            title: 'Upcoming Events (${_events.length})',
            child: _loading
                ? const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))
                : _events.isEmpty
                    ? const Padding(padding: EdgeInsets.all(20), child: Text('No calendar events scheduled yet.'))
                    : Column(
                        children: _events.map((ev) {
                          return ListTile(
                            leading: const CircleAvatar(child: Icon(Icons.event_outlined, size: 18)),
                            title: Text('${ev['title'] ?? ''}', style: const TextStyle(fontWeight: FontWeight.w700)),
                            subtitle: Text('${ev['event_type'] ?? ''} • ${ev['location'] ?? ''} • ${ev['start_at'] ?? ''}'),
                            trailing: IconButton(
                              icon: const Icon(Icons.delete_outline, color: Colors.redAccent),
                              onPressed: () async {
                                await _api.delete('/api/calendar/events/${ev['id']}');
                                if (mounted) _load();
                              },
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

class MasterMessagesScreen extends StatefulWidget {
  const MasterMessagesScreen({super.key});

  @override
  State<MasterMessagesScreen> createState() => _MasterMessagesScreenState();
}

class _MasterMessagesScreenState extends State<MasterMessagesScreen> {
  final _api = MasterApiService();
  final _msgCtrl = TextEditingController();
  bool _loading = true;
  List<Map<String, dynamic>> _threads = [];
  List<Map<String, dynamic>> _messages = [];
  String? _selectedThreadId;

  @override
  void initState() {
    super.initState();
    _loadThreads();
  }

  @override
  void dispose() {
    _msgCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadThreads() async {
    setState(() => _loading = true);
    try {
      final res = await _api.get('/api/messages/threads');
      final rows = List<Map<String, dynamic>>.from((res['data'] as List? ?? []).map((e) => Map<String, dynamic>.from(e)));
      if (!mounted) return;
      setState(() {
        _threads = rows;
        _selectedThreadId ??= rows.isNotEmpty ? '${rows.first['id']}' : null;
        _loading = false;
      });
      if (_selectedThreadId != null) {
        _loadMessages(_selectedThreadId!);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      showMasterToast(context, e.toString().replaceFirst('Exception: ', ''), isError: true);
    }
  }

  Future<void> _loadMessages(String threadId) async {
    final res = await _api.get('/api/messages/threads/$threadId');
    if (!mounted) return;
    setState(() {
      _messages = List<Map<String, dynamic>>.from((res['data'] as List? ?? []).map((e) => Map<String, dynamic>.from(e)));
    });
  }

  Future<void> _send() async {
    final txt = _msgCtrl.text.trim();
    if (txt.isEmpty || _selectedThreadId == null) return;
    _msgCtrl.clear();
    await _api.post('/api/messages/threads/$_selectedThreadId/send', {'content': txt});
    _loadMessages(_selectedThreadId!);
  }

  Future<void> _newThread() async {
    final titleCtrl = TextEditingController();
    final initCtrl = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('New Internal / Partner Channel'),
        content: SizedBox(
          width: 400,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: titleCtrl, decoration: const InputDecoration(labelText: 'Channel Title *')),
              const SizedBox(height: 10),
              TextField(controller: initCtrl, maxLines: 2, decoration: const InputDecoration(labelText: 'Opening Message')),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Cancel')),
          FilledButton(
            onPressed: () async {
              if (titleCtrl.text.trim().isEmpty) return;
              final res = await _api.post('/api/messages/threads', {
                'participant_ids': [],
                'title': titleCtrl.text.trim(),
                'thread_type': 'partner_channel',
                'initial_message': initCtrl.text.trim(),
              });
              final created = Map<String, dynamic>.from(res['data'] ?? {});
              if (ctx.mounted) Navigator.of(ctx).pop();
              if (mounted) {
                setState(() => _selectedThreadId = '${created['id']}');
                _loadThreads();
              }
            },
            child: const Text('Create Thread'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MasterPageHeader(
            eyebrow: 'REAL-TIME COMMS',
            title: 'Company & Partner Messaging',
            subtitle: 'Direct channels with SHAMIIT leadership, partner ops & enterprise success.',
            icon: Icons.chat_bubble_outline,
            onRefresh: _loadThreads,
            actions: [
              FilledButton.icon(
                onPressed: _newThread,
                icon: const Icon(Icons.add_comment_outlined, size: 18),
                label: const Text('+ New Channel'),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : LayoutBuilder(
                    builder: (context, constraints) {
                      final wide = constraints.maxWidth >= 780;
                      final threadList = MasterSectionCard(
                        title: 'Channels (${_threads.length})',
                        child: _threads.isEmpty
                            ? const Text('No active message channels.')
                            : Column(
                                children: _threads.map((t) {
                                  final sel = '${t['id']}' == _selectedThreadId;
                                  return ListTile(
                                    selected: sel,
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                    title: Text('${t['title'] ?? 'Thread'}', style: const TextStyle(fontWeight: FontWeight.w700)),
                                    subtitle: Text('${t['last_message'] ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis),
                                    onTap: () {
                                      setState(() => _selectedThreadId = '${t['id']}');
                                      _loadMessages('${t['id']}');
                                    },
                                  );
                                }).toList(),
                              ),
                      );
                      final chatBox = MasterSectionCard(
                        title: 'Conversation',
                        child: Column(
                          children: [
                            SizedBox(
                              height: 320,
                              child: _messages.isEmpty
                                  ? const Center(child: Text('Select or start a channel to message.'))
                                  : ListView.builder(
                                      itemCount: _messages.length,
                                      itemBuilder: (_, i) {
                                        final m = _messages[i];
                                        return Padding(
                                          padding: const EdgeInsets.only(bottom: 10),
                                          child: Container(
                                            padding: const EdgeInsets.all(10),
                                            decoration: BoxDecoration(
                                              color: cs.surfaceContainerHighest.withValues(alpha: 0.4),
                                              borderRadius: BorderRadius.circular(10),
                                            ),
                                            child: Column(
                                              crossAxisAlignment: CrossAxisAlignment.start,
                                              children: [
                                                Text('${m['sender_name'] ?? ''}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12)),
                                                const SizedBox(height: 4),
                                                Text('${m['content'] ?? ''}'),
                                              ],
                                            ),
                                          ),
                                        );
                                      },
                                    ),
                            ),
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                Expanded(
                                  child: TextField(
                                    controller: _msgCtrl,
                                    onSubmitted: (_) => _send(),
                                    decoration: const InputDecoration(hintText: 'Write a message...'),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                FilledButton.icon(
                                  onPressed: _send,
                                  icon: const Icon(Icons.send, size: 16),
                                  label: const Text('Send'),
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
                            Expanded(flex: 4, child: SingleChildScrollView(child: threadList)),
                            const SizedBox(width: 16),
                            Expanded(flex: 7, child: SingleChildScrollView(child: chatBox)),
                          ],
                        );
                      }
                      return SingleChildScrollView(
                        child: Column(
                          children: [threadList, const SizedBox(height: 16), chatBox],
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class MasterAiChatScreen extends StatefulWidget {
  const MasterAiChatScreen({super.key});

  @override
  State<MasterAiChatScreen> createState() => _MasterAiChatScreenState();
}

class _MasterAiChatScreenState extends State<MasterAiChatScreen> {
  final _api = MasterApiService();
  final _promptCtrl = TextEditingController();
  bool _loading = true;
  bool _sending = false;
  List<Map<String, dynamic>> _sessions = [];
  List<Map<String, dynamic>> _messages = [];
  String? _sessionId;

  @override
  void initState() {
    super.initState();
    _loadSessions();
  }

  @override
  void dispose() {
    _promptCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadSessions() async {
    setState(() => _loading = true);
    try {
      final res = await _api.get('/api/ai-chat/sessions');
      final rows = List<Map<String, dynamic>>.from((res['data'] as List? ?? []).map((e) => Map<String, dynamic>.from(e)));
      if (!mounted) return;
      setState(() {
        _sessions = rows;
        _sessionId ??= rows.isNotEmpty ? '${rows.first['id']}' : null;
        _loading = false;
      });
      if (_sessionId != null) _loadMessages(_sessionId!);
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      showMasterToast(context, e.toString().replaceFirst('Exception: ', ''), isError: true);
    }
  }

  Future<void> _loadMessages(String sid) async {
    final res = await _api.get('/api/ai-chat/sessions/$sid/messages');
    if (!mounted) return;
    setState(() {
      _messages = List<Map<String, dynamic>>.from((res['data'] as List? ?? []).map((e) => Map<String, dynamic>.from(e)));
    });
  }

  Future<void> _sendPrompt() async {
    final prompt = _promptCtrl.text.trim();
    if (prompt.isEmpty || _sending) return;
    _promptCtrl.clear();
    setState(() {
      _sending = true;
      _messages.add({'role': 'user', 'content': prompt});
    });
    try {
      final raw = await _api.postAiStream('/api/ai-chat/stream', {
        if (_sessionId != null) 'session_id': _sessionId,
        'prompt': prompt,
      });
      final buf = StringBuffer();
      String? newSid = _sessionId;
      for (final line in raw.split('\n')) {
        if (!line.startsWith('data:')) continue;
        final payload = line.substring(5).trim();
        if (payload == '[DONE]' || payload.isEmpty) continue;
        final decoded = jsonDecode(payload);
        if (decoded is Map<String, dynamic>) {
          newSid ??= decoded['session_id']?.toString();
          buf.write(decoded['delta']?.toString() ?? '');
        }
      }
      if (!mounted) return;
      setState(() {
        _sessionId = newSid;
        _messages.add({'role': 'assistant', 'content': buf.toString()});
        _sending = false;
      });
      _loadSessions();
    } catch (e) {
      if (!mounted) return;
      setState(() => _sending = false);
      showMasterToast(context, e.toString().replaceFirst('Exception: ', ''), isError: true);
    }
  }

  TextSpan _buildRichMarkdown(String raw, TextStyle baseStyle) {
    final spans = <InlineSpan>[];
    final parts = raw.split('**');
    for (var i = 0; i < parts.length; i++) {
      if (parts[i].isEmpty) continue;
      spans.add(TextSpan(
        text: parts[i],
        style: i.isOdd ? baseStyle.copyWith(fontWeight: FontWeight.w800) : baseStyle,
      ));
    }
    return TextSpan(children: spans, style: baseStyle);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MasterPageHeader(
            eyebrow: 'SHAMI EXECUTIVE COPILOT',
            title: 'Company AI Chat',
            subtitle: 'Ask questions grounded in live Partner metrics, quotas, MRR & SLA telemetry.',
            icon: Icons.smart_toy_outlined,
            actions: [
              OutlinedButton.icon(
                onPressed: () => setState(() {
                  _sessionId = null;
                  _messages = [];
                }),
                icon: const Icon(Icons.add, size: 16),
                label: const Text('New Session'),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Theme.of(context).cardColor,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: cs.outlineVariant.withValues(alpha: 0.45)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'Executive Copilot Session (${_sessions.length} saved)',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                        ),
                        if (_sessions.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          SizedBox(
                            height: 36,
                            child: ListView(
                              scrollDirection: Axis.horizontal,
                              children: _sessions.map((s) {
                                final sel = '${s['id']}' == _sessionId;
                                return Padding(
                                  padding: const EdgeInsets.only(right: 8),
                                  child: ChoiceChip(
                                    label: Text('${s['title'] ?? 'Chat'}'),
                                    selected: sel,
                                    onSelected: (_) {
                                      setState(() => _sessionId = '${s['id']}');
                                      _loadMessages('${s['id']}');
                                    },
                                  ),
                                );
                              }).toList(),
                            ),
                          ),
                        ],
                        const SizedBox(height: 12),
                        Expanded(
                          child: _messages.isEmpty
                              ? const Center(child: Text('Ask Shami Executive AI about partner MRR, active schools or growth...'))
                              : ListView.builder(
                                  itemCount: _messages.length,
                                  itemBuilder: (_, i) {
                                    final m = _messages[i];
                                    final isUser = '${m['role']}' == 'user';
                                    final baseStyle = Theme.of(context).textTheme.bodyMedium ?? const TextStyle(fontSize: 14);
                                    return Align(
                                      alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
                                      child: Container(
                                        margin: const EdgeInsets.only(bottom: 10),
                                        padding: const EdgeInsets.all(12),
                                        constraints: const BoxConstraints(maxWidth: 620),
                                        decoration: BoxDecoration(
                                          color: isUser
                                              ? cs.primary.withValues(alpha: 0.14)
                                              : cs.surfaceContainerHighest.withValues(alpha: 0.55),
                                          borderRadius: BorderRadius.circular(12),
                                        ),
                                        child: SelectableText.rich(
                                          _buildRichMarkdown('${m['content'] ?? ''}', baseStyle),
                                        ),
                                      ),
                                    );
                                  },
                                ),
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _promptCtrl,
                                onSubmitted: (_) => _sendPrompt(),
                                decoration: const InputDecoration(hintText: 'Ask Shami Executive AI...'),
                              ),
                            ),
                            const SizedBox(width: 8),
                            FilledButton.icon(
                              onPressed: _sending ? null : _sendPrompt,
                              icon: const Icon(Icons.auto_awesome, size: 16),
                              label: Text(_sending ? 'Thinking...' : 'Ask AI'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
