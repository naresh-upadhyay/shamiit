import 'dart:async';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shamiit_core/shamiit_core.dart';

class CompanyHomeScreen extends StatefulWidget {
  const CompanyHomeScreen({super.key});

  @override
  State<CompanyHomeScreen> createState() => _CompanyHomeScreenState();
}

class _CompanyHomeScreenState extends State<CompanyHomeScreen> {
  final _scrollCtrl = ScrollController();
  final _servicesKey = GlobalKey();
  final _venturesKey = GlobalKey();
  final _plansKey = GlobalKey();
  final _contactKey = GlobalKey();

  Map<String, dynamic> _stats = {};
  List<Map<String, dynamic>> _plans = [];
  bool _annualBilling = false;

  bool _chatOpen = false;
  bool _showContactForm = false;
  bool _chatSending = false;
  String? _convId;
  String? _sessionToken;
  String _handoverStatus = 'AI_ACTIVE';
  String? _assignedAgentName;
  Timer? _chatPollTimer;
  final List<Map<String, String>> _chatMsgs = [
    {
      'role': 'ai',
      'sender_name': 'Shami AI Concierge',
      'text':
          'Welcome to SHAMIIT Innovations (LLPIN: ABZ-3395)! Share your contact details to stay connected or ask about software engineering, AI automation, B2B Partner licensing, and pricing.'
    }
  ];
  final _chatCtrl = TextEditingController();
  final _chatNameCtrl = TextEditingController();
  final _chatEmailCtrl = TextEditingController();
  final _chatPhoneCtrl = TextEditingController();
  final _chatScrollCtrl = ScrollController();
  final _nameCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _companyCtrl = TextEditingController();
  final _msgCtrl = TextEditingController();
  String _inquiryType = 'partnership';
  List<Map<String, String>> _inquiryTypes = const [
    {'code': 'partnership', 'label': 'EduSHAMIIT B2B Partner'},
    {'code': 'software', 'label': 'Custom Software / AI Project'},
    {'code': 'enterprise', 'label': 'Enterprise Cloud Deployment'},
  ];
  bool _submitting = false;

  static const _services = [
    ('Custom Software Engineering', 'Bespoke scalable architectures engineered in Python, FastAPI, Flutter & PostgreSQL.', Icons.code_rounded, Color(0xFF10B981)),
    ('Web & SaaS Applications', 'Multi-tenant cloud portals, custom DNS white-labeling & high-speed Edge delivery.', Icons.language_rounded, Color(0xFF0EA5E9)),
    ('Android & iOS Mobile Apps', 'High-craft Flutter cross-platform consumer & enterprise mobile ecosystems.', Icons.phone_android_rounded, Color(0xFF6366F1)),
    ('AI & Generative AI Agents', 'RAG pipelines, domain copilots, automated workflows & voice/chat concierge systems.', Icons.psychology_outlined, Color(0xFF8B5CF6)),
    ('ERP & CRM Ecosystems', 'End-to-end institutional, campus, healthcare & B2B operations backbones.', Icons.account_tree_outlined, Color(0xFFF59E0B)),
    ('Business Automation', 'Zero-touch billing, GST compliance, webhook orchestration & scheduled reporting.', Icons.auto_awesome_motion_rounded, Color(0xFFEC4899)),
    ('Cloud, DevOps & Supabase', 'Docker microservices, Supabase Auth/DB/Storage, Redis & high-availability Nginx.', Icons.cloud_done_outlined, Color(0xFF14B8A6)),
    ('IT Consulting & Technical SEO', 'Performance audits, digital growth engineering & enterprise transformation.', Icons.trending_up_rounded, Color(0xFF3B82F6)),
  ];

  static const _ventures = [
    ('EduSHAMIIT Cloud ERP', 'Flagship multi-tenant institute, college & university OS powered by B2B Partner nodes.', 'EDUCATION SaaS', Color(0xFF10B981), Icons.school_rounded),
    ('Apna Institute App', 'Campus attendance, parent alerts, digital fee ledger & homework companion.', 'MOBILE APP', Color(0xFF0EA5E9), Icons.smartphone_rounded),
    ('Kisan Mitra AI', 'Multilingual AI advisory ecosystem empowering precision agriculture & farmers.', 'AGRITECH AI', Color(0xFF22C55E), Icons.eco_rounded),
    ('Offcampuscareer', 'Job portal, Training & Internship Program (TIP) and placement acceleration.', 'CAREER TECH', Color(0xFF6366F1), Icons.work_outline_rounded),
    ('Developers Studio', 'SDKs, open developer tools, interactive web engines & multi-platform games.', 'DEV TOOLS', Color(0xFFF59E0B), Icons.terminal_rounded),
    ('MedNeet & IIT JEE KING', 'Adaptive exam prep, mock tests & personalized analytics for medical/engineering aspirants.', 'EDTECH PREP', Color(0xFFEC4899), Icons.biotech_rounded),
  ];

  static const _lifecycle = [
    ('01', 'Discover', 'Deep-dive architecture & domain research'),
    ('02', 'Plan', 'Sprint roadmap, milestones & SLA alignment'),
    ('03', 'Design', 'High-contrast accessible UI/UX systems'),
    ('04', 'Build', 'Production microservices & CI/CD rigor'),
    ('05', 'Validate', 'Automated pytest, Flutter & Chrome E2E QA'),
    ('06', 'Deploy', 'Edge TLS, Supabase cloud & 24/7 telemetry'),
  ];

  @override
  void initState() {
    super.initState();
    _loadOverview();
  }

  @override
  void dispose() {
    _chatPollTimer?.cancel();
    _scrollCtrl.dispose();
    _chatCtrl.dispose();
    _chatNameCtrl.dispose();
    _chatEmailCtrl.dispose();
    _chatPhoneCtrl.dispose();
    _chatScrollCtrl.dispose();
    _nameCtrl.dispose();
    _emailCtrl.dispose();
    _companyCtrl.dispose();
    _msgCtrl.dispose();
    super.dispose();
  }

  void _startChatPolling() {
    _chatPollTimer?.cancel();
    if (_convId == null || !_chatOpen) return;
    _chatPollTimer = Timer.periodic(const Duration(seconds: 3), (_) {
      _pollChatMessages();
    });
  }

  void _syncChatStateFromBundle(Map<String, dynamic> data) {
    final rawMsgs = data['messages'] as List<dynamic>? ?? [];
    final serverMsgs = <Map<String, String>>[];
    for (final m in rawMsgs) {
      if (m is! Map) continue;
      final role = (m['sender_type'] ?? 'ai').toString().toLowerCase();
      final sname = (m['sender_name'] ??
              (role == 'agent'
                  ? 'SHAMIIT Engineer'
                  : (role == 'visitor' ? 'You' : 'Shami AI Concierge')))
          .toString();
      final body = (m['content'] ?? m['body_text'] ?? '').toString();
      if (body.trim().isEmpty) continue;
      serverMsgs.add({
        'role': role,
        'sender_name': sname,
        'text': body,
      });
    }
    if (!mounted) return;
    setState(() {
      if (data['conversation_id'] != null) {
        _convId = data['conversation_id'].toString();
      }
      if (data['session_token'] != null) {
        _sessionToken = data['session_token'].toString();
      }
      if (data['handover_status'] != null) {
        _handoverStatus = data['handover_status'].toString().toUpperCase();
      }
      _assignedAgentName = data['assigned_agent_name']?.toString();
      if (serverMsgs.isNotEmpty) {
        _chatMsgs
          ..clear()
          ..addAll(serverMsgs);
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_chatScrollCtrl.hasClients) {
        _chatScrollCtrl.jumpTo(_chatScrollCtrl.position.maxScrollExtent);
      }
    });
  }

  Future<void> _pollChatMessages() async {
    final cid = _convId;
    if (cid == null || !_chatOpen || !mounted) return;
    try {
      final tok = _sessionToken != null ? '?session_token=${Uri.encodeQueryComponent(_sessionToken!)}' : '';
      final res = await MasterApiService().get('/api/public/live-chat/$cid/messages$tok');
      final data = res['data'] as Map<String, dynamic>?;
      if (data != null && mounted) {
        _syncChatStateFromBundle(data);
      }
    } catch (_) {}
  }

  Future<void> _requestHumanAgent() async {
    try {
      if (_convId == null) {
        await _sendChat(requestHandover: true, overrideMessage: 'Please connect me with a live SHAMIIT engineer.');
        return;
      }
      final res = await MasterApiService().post('/api/public/live-chat/$_convId/handover', {});
      final data = res['data'] as Map<String, dynamic>?;
      if (data != null && mounted) {
        _syncChatStateFromBundle(data);
        _startChatPolling();
      }
    } catch (e) {
      if (mounted) showMasterToast(context, e.toString(), isError: true);
    }
  }

  void _scrollTo(GlobalKey key) {
    final ctx = key.currentContext;
    if (ctx != null) {
      Scrollable.ensureVisible(ctx, duration: const Duration(milliseconds: 450), curve: Curves.easeOutCubic);
    }
  }

  Future<void> _loadOverview() async {
    try {
      final results = await Future.wait([
        MasterApiService().get('/api/public/overview'),
        MasterApiService()
            .get('/api/public/lookups/COMPANY_INQUIRY_TYPE')
            .catchError((_) => <String, dynamic>{}),
      ]);
      if (!mounted) return;
      final res = results[0];
      final lkpRes = results[1];
      final data = res['data'] as Map<String, dynamic>? ?? {};
      final lkpVals = (lkpRes['data']?['values'] as List<dynamic>? ?? [])
          .whereType<Map>()
          .map((e) => {
                'code': (e['code'] ?? '').toString(),
                'label': (e['label'] ?? '').toString(),
              })
          .where((e) => e['code']!.isNotEmpty && e['label']!.isNotEmpty)
          .toList();
      setState(() {
        _stats = Map<String, dynamic>.from(data['stats'] as Map? ?? {});
        _plans = (data['plans'] as List<dynamic>? ?? [])
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        if (lkpVals.isNotEmpty) {
          _inquiryTypes = lkpVals;
          if (!_inquiryTypes.any((e) => e['code'] == _inquiryType)) {
            _inquiryType = _inquiryTypes.first['code']!;
          }
        }
      });
    } catch (_) {}
  }

  Future<void> _sendInquiry() async {
    if (_nameCtrl.text.trim().isEmpty || _emailCtrl.text.trim().isEmpty || _msgCtrl.text.trim().isEmpty) {
      showMasterToast(context, 'Please fill Name, Work Email, and Project / Partner Requirements', isError: true);
      return;
    }
    setState(() => _submitting = true);
    try {
      await MasterApiService().post('/api/public/contact', {
        'full_name': _nameCtrl.text.trim(),
        'email': _emailCtrl.text.trim(),
        'company_name': _companyCtrl.text.trim(),
        'inquiry_type': _inquiryType,
        'message': _msgCtrl.text.trim(),
      });
      if (!mounted) return;
      _nameCtrl.clear();
      _emailCtrl.clear();
      _companyCtrl.clear();
      _msgCtrl.clear();
      showMasterToast(context, 'Inquiry received by SHAMIIT team! Our advisors will reach out shortly.');
    } catch (e) {
      showMasterToast(context, e.toString(), isError: true);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _sendChat({bool requestHandover = false, String? overrideMessage}) async {
    final text = (overrideMessage ?? _chatCtrl.text).trim();
    if (text.isEmpty || _chatSending) return;
    if (overrideMessage == null) _chatCtrl.clear();
    final vName = _chatNameCtrl.text.trim().isNotEmpty ? _chatNameCtrl.text.trim() : 'Website Visitor';
    final vEmail = _chatEmailCtrl.text.trim();
    final vPhone = _chatPhoneCtrl.text.trim();
    setState(() {
      _chatSending = true;
      _chatMsgs.add({'role': 'visitor', 'sender_name': vName, 'text': text});
    });
    try {
      final res = await MasterApiService().post('/api/public/live-chat', {
        if (_convId != null) 'conversation_id': _convId,
        if (_sessionToken != null) 'session_token': _sessionToken,
        'visitor_name': vName,
        'visitor_email': vEmail,
        'visitor_phone': vPhone,
        'request_handover': requestHandover,
        'message': text,
      });
      if (!mounted) return;
      final data = res['data'] as Map<String, dynamic>? ?? {};
      _syncChatStateFromBundle(data);
      _startChatPolling();
    } catch (_) {
      if (mounted) {
        setState(() => _chatMsgs.add({'role': 'ai', 'sender_name': 'Shami AI Concierge', 'text': 'Please reach our partner desk at support@shamiit.com.'}));
      }
    } finally {
      if (mounted) setState(() => _chatSending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final isWide = width >= 920;
    final isTablet = width >= 640;
    final primary = Theme.of(context).colorScheme.primary;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surface = isDark ? const Color(0xFF0F172A) : Colors.white;
    final border = isDark ? const Color(0xFF1E293B) : const Color(0xFFE2E8F0);
    final muted = isDark ? const Color(0xFF94A3B8) : const Color(0xFF475569);

    return Scaffold(
      appBar: PreferredSize(
        preferredSize: const Size.fromHeight(66),
        child: Container(
          decoration: BoxDecoration(
            color: (isDark ? const Color(0xFF090E1A) : Colors.white).withValues(alpha: 0.94),
            border: Border(bottom: BorderSide(color: border)),
          ),
          child: SafeArea(
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: isWide ? 40 : 12),
              child: Row(
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Image.asset(
                      'assets/images/shamiit_logo.png',
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [primary, Color.lerp(primary, const Color(0xFF06B6D4), 0.35)!],
                          ),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Icon(Icons.hub_rounded, color: Colors.white, size: 19),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Flexible(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'SHAMIIT',
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.outfit(fontWeight: FontWeight.w800, fontSize: isWide ? 19 : 16),
                        ),
                        if (isTablet)
                          Text(
                            'SHAMI INNOVATION & TECHNOLOGIES LLP',
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.dmSans(fontSize: 9.5, fontWeight: FontWeight.w700, letterSpacing: 0.9, color: muted),
                          ),
                      ],
                    ),
                  ),
                  if (isWide) ...[
                    const Spacer(),
                    TextButton(onPressed: () => _scrollTo(_servicesKey), child: const Text('Services')),
                    TextButton(onPressed: () => _scrollTo(_venturesKey), child: const Text('Ecosystem')),
                    TextButton(onPressed: () => _scrollTo(_plansKey), child: const Text('Partner Plans')),
                    TextButton(onPressed: () => _scrollTo(_contactKey), child: const Text('Contact')),
                    const SizedBox(width: 10),
                  ] else
                    const Spacer(),
                  if (isTablet)
                    TextButton(
                      onPressed: () => context.go('/activate-partner'),
                      child: const Text('Activate Partner'),
                    )
                  else
                    TextButton(
                      onPressed: () => context.go('/activate-partner'),
                      child: const Text('Activate'),
                    ),
                  const SizedBox(width: 6),
                  FilledButton.icon(
                    onPressed: () => context.go('/login'),
                    icon: const Icon(Icons.lock_open_rounded, size: 16),
                    label: Text(isTablet ? 'Company Login' : 'Login'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
      body: Stack(
        children: [
          SingleChildScrollView(
            controller: _scrollCtrl,
            padding: EdgeInsets.symmetric(horizontal: isWide ? 48 : 16, vertical: 28),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1180),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // 1. HERO BANNER
                    Container(
                      padding: EdgeInsets.all(isWide ? 44 : 22),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            const Color(0xFF090E1A),
                            const Color(0xFF0F172A),
                            Color.lerp(const Color(0xFF0F172A), primary, 0.35)!,
                          ],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(color: primary.withValues(alpha: 0.3)),
                        boxShadow: [
                          BoxShadow(
                            color: primary.withValues(alpha: 0.14),
                            blurRadius: 34,
                            offset: const Offset(0, 14),
                          ),
                        ],
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 10,
                            runSpacing: 8,
                            children: [
                              _HeroPill('LLPIN: ABZ-3395 • MCA REGISTERED', primary),
                              _HeroPill('GREATER NOIDA, INDIA', const Color(0xFF0EA5E9)),
                              _HeroPill('SUPABASE + MULTI-TENANT CLOUD', const Color(0xFF8B5CF6)),
                            ],
                          ),
                          const SizedBox(height: 20),
                          Text(
                            'Software, AI & Digital Innovation\nfor the Real World.',
                            style: GoogleFonts.outfit(
                              fontSize: isWide ? 42 : 27,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                              height: 1.12,
                            ),
                          ),
                          const SizedBox(height: 14),
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 760),
                            child: Text(
                              'Shami Innovation and Technologies LLP builds scalable enterprise platforms, EduSHAMIIT B2B Partner cloud ecosystems, Generative AI solutions, and high-craft mobile apps engineered for accountability and speed.',
                              style: GoogleFonts.dmSans(fontSize: isWide ? 16 : 14, color: const Color(0xFFCBD5E1), height: 1.55),
                            ),
                          ),
                          const SizedBox(height: 24),
                          Wrap(
                            spacing: 12,
                            runSpacing: 12,
                            children: [
                              FilledButton.icon(
                                onPressed: () => context.go('/login'),
                                style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 15)),
                                icon: const Icon(Icons.space_dashboard_rounded, size: 18),
                                label: const Text('Open Master Control Plane'),
                              ),
                              OutlinedButton.icon(
                                onPressed: () => _scrollTo(_plansKey),
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: Colors.white,
                                  side: const BorderSide(color: Color(0xFF475569)),
                                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 15),
                                ),
                                icon: const Icon(Icons.workspace_premium_outlined, size: 18),
                                label: const Text('Explore Partner Licensing'),
                              ),
                              TextButton.icon(
                                onPressed: () => _scrollTo(_contactKey),
                                style: TextButton.styleFrom(
                                  foregroundColor: const Color(0xFF6EE7B7),
                                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
                                ),
                                icon: const Icon(Icons.chat_outlined, size: 18),
                                label: const Text('Book Architecture Call'),
                              ),
                            ],
                          ),
                          const SizedBox(height: 28),
                          Container(
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.05),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
                            ),
                            child: Wrap(
                              spacing: 28,
                              runSpacing: 14,
                              children: [
                                _HeroStat('${_stats['partners'] ?? 3}+', 'Active B2B Partners'),
                                _HeroStat('${_stats['institutes'] ?? 35}+', 'Institutes Under Partners'),
                                const _HeroStat('99.98%', 'Cloud & Edge Uptime'),
                                const _HeroStat('6+', 'Production Ventures'),
                                const _HeroStat('24/7', 'Zero-Trust Telemetry'),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 36),

                    // 2. SERVICES SECTION
                    Container(
                      key: _servicesKey,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _SectionHeader(
                            eyebrow: 'TECHNOLOGY SERVICES',
                            title: 'One Innovation Company. Built Around Your Requirements.',
                            subtitle: 'Full-cycle software engineering, Generative AI systems, ERP automation & DevOps orchestration.',
                            primary: primary,
                          ),
                          const SizedBox(height: 18),
                          LayoutBuilder(
                            builder: (context, c) {
                              final cols = c.maxWidth >= 1020 ? 4 : (c.maxWidth >= 620 ? 2 : 1);
                              final cardW = (c.maxWidth - (cols - 1) * 14) / cols;
                              return Wrap(
                                spacing: 14,
                                runSpacing: 14,
                                children: _services.map((s) {
                                  return Container(
                                    width: cardW,
                                    padding: const EdgeInsets.all(18),
                                    decoration: BoxDecoration(
                                      color: surface,
                                      borderRadius: BorderRadius.circular(16),
                                      border: Border.all(color: border),
                                    ),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Container(
                                          padding: const EdgeInsets.all(10),
                                          decoration: BoxDecoration(
                                            color: s.$4.withValues(alpha: 0.13),
                                            borderRadius: BorderRadius.circular(10),
                                          ),
                                          child: Icon(s.$3, color: s.$4, size: 20),
                                        ),
                                        const SizedBox(height: 12),
                                        Text(s.$1, style: GoogleFonts.outfit(fontSize: 15.5, fontWeight: FontWeight.w700)),
                                        const SizedBox(height: 6),
                                        Text(s.$2, style: GoogleFonts.dmSans(fontSize: 12.5, color: muted, height: 1.45)),
                                      ],
                                    ),
                                  );
                                }).toList(),
                              );
                            },
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 36),

                    // 3. VENTURES & ECOSYSTEM
                    Container(
                      key: _venturesKey,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _SectionHeader(
                            eyebrow: 'MULTIPLE TECHNOLOGY ECOSYSTEMS',
                            title: 'Products We Build. Problems We Solve.',
                            subtitle: 'From EduSHAMIIT multi-tenant institute infrastructure to Agritech AI & Career Platforms.',
                            primary: primary,
                          ),
                          const SizedBox(height: 18),
                          LayoutBuilder(
                            builder: (context, c) {
                              final cols = c.maxWidth >= 960 ? 3 : (c.maxWidth >= 600 ? 2 : 1);
                              final cardW = (c.maxWidth - (cols - 1) * 16) / cols;
                              return Wrap(
                                spacing: 16,
                                runSpacing: 16,
                                children: _ventures.map((v) {
                                  return Container(
                                    width: cardW,
                                    padding: const EdgeInsets.all(20),
                                    decoration: BoxDecoration(
                                      color: surface,
                                      borderRadius: BorderRadius.circular(18),
                                      border: Border.all(color: border),
                                    ),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                          children: [
                                            Container(
                                              padding: const EdgeInsets.all(10),
                                              decoration: BoxDecoration(
                                                color: v.$4.withValues(alpha: 0.14),
                                                borderRadius: BorderRadius.circular(10),
                                              ),
                                              child: Icon(v.$5, color: v.$4, size: 22),
                                            ),
                                            Container(
                                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                              decoration: BoxDecoration(
                                                color: v.$4.withValues(alpha: 0.12),
                                                borderRadius: BorderRadius.circular(20),
                                              ),
                                              child: Text(v.$3, style: GoogleFonts.dmSans(fontSize: 10, fontWeight: FontWeight.w800, color: v.$4)),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 14),
                                        Text(v.$1, style: GoogleFonts.outfit(fontSize: 17, fontWeight: FontWeight.w800)),
                                        const SizedBox(height: 6),
                                        Text(v.$2, style: GoogleFonts.dmSans(fontSize: 13, color: muted, height: 1.45)),
                                      ],
                                    ),
                                  );
                                }).toList(),
                              );
                            },
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 36),

                    // 4. 6-STAGE ENGINEERING PROCESS
                    Container(
                      padding: const EdgeInsets.all(24),
                      decoration: BoxDecoration(
                        color: surface,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _SectionHeader(
                            eyebrow: 'HOW WE SHIP',
                            title: 'From Your Idea to a Verified Cloud Solution',
                            subtitle: 'Discover -> Plan -> Design -> Build -> Validate -> Deploy.',
                            primary: primary,
                          ),
                          const SizedBox(height: 18),
                          LayoutBuilder(
                            builder: (context, c) {
                              final cols = c.maxWidth >= 960 ? 6 : (c.maxWidth >= 600 ? 3 : 2);
                              final stepW = (c.maxWidth - (cols - 1) * 12) / cols;
                              return Wrap(
                                spacing: 12,
                                runSpacing: 12,
                                children: _lifecycle.map((st) {
                                  return Container(
                                    width: stepW,
                                    padding: const EdgeInsets.all(14),
                                    decoration: BoxDecoration(
                                      color: isDark ? const Color(0xFF111827) : const Color(0xFFF8FAFC),
                                      borderRadius: BorderRadius.circular(14),
                                      border: Border.all(color: border),
                                    ),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(st.$1, style: GoogleFonts.outfit(fontSize: 12, fontWeight: FontWeight.w800, color: primary)),
                                        const SizedBox(height: 4),
                                        Text(st.$2, style: GoogleFonts.outfit(fontSize: 15, fontWeight: FontWeight.w700)),
                                        const SizedBox(height: 4),
                                        Text(st.$3, style: GoogleFonts.dmSans(fontSize: 11.5, color: muted, height: 1.35)),
                                      ],
                                    ),
                                  );
                                }).toList(),
                              );
                            },
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 36),

                    // 5. PARTNER LICENSING PLANS
                    Container(
                      key: _plansKey,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          LayoutBuilder(
                            builder: (context, hc) {
                              final stackHeader = hc.maxWidth < 680;
                              final hdr = _SectionHeader(
                                eyebrow: 'B2B PARTNER ECOSYSTEM',
                                title: 'EduSHAMIIT White-Label Partner Tiers',
                                subtitle: 'Launch and monetize your regional EdTech cloud with custom domains, billing & telemetry.',
                                primary: primary,
                              );
                              final toggle = SegmentedButton<bool>(
                                segments: const [
                                  ButtonSegment(value: false, label: Text('Monthly')),
                                  ButtonSegment(value: true, label: Text('Annual (-17%)')),
                                ],
                                selected: {_annualBilling},
                                onSelectionChanged: (s) => setState(() => _annualBilling = s.first),
                              );
                              if (stackHeader) {
                                return Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [hdr, const SizedBox(height: 12), toggle],
                                );
                              }
                              return Row(
                                children: [
                                  Expanded(child: hdr),
                                  const SizedBox(width: 12),
                                  toggle,
                                ],
                              );
                            },
                          ),
                          const SizedBox(height: 18),
                          LayoutBuilder(
                            builder: (context, c) {
                              final cols = c.maxWidth >= 900 ? 3 : (c.maxWidth >= 600 ? 2 : 1);
                              final w = (c.maxWidth - (cols - 1) * 16) / cols;
                              return Wrap(
                                spacing: 16,
                                runSpacing: 16,
                                children: _plans.map((p) {
                                  final isGrowth = '${p['code']}' == 'growth_partner';
                                  final rawMonthly = double.tryParse('${p['monthly_fee'] ?? 0}') ?? 0;
                                  final rawAnnual = double.tryParse('${p['annual_fee'] ?? 0}') ?? 0;
                                  final displayFee = _annualBilling
                                      ? (rawAnnual > 0 ? (rawAnnual / 12).round() : (rawMonthly * 0.83).round())
                                      : rawMonthly.round();
                                  final feats = (p['features'] as List? ?? []).map((e) => '$e').toList();
                                  return Container(
                                    width: w,
                                    padding: const EdgeInsets.all(22),
                                    decoration: BoxDecoration(
                                      color: surface,
                                      borderRadius: BorderRadius.circular(18),
                                      border: Border.all(
                                        color: isGrowth ? primary : border,
                                        width: isGrowth ? 2 : 1,
                                      ),
                                    ),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Expanded(
                                              child: Text(
                                                '${p['name'] ?? ''}',
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: GoogleFonts.outfit(fontSize: 19, fontWeight: FontWeight.w800),
                                              ),
                                            ),
                                            if (isGrowth) ...[
                                              const SizedBox(width: 8),
                                              Container(
                                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                                decoration: BoxDecoration(color: primary.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(12)),
                                                child: Text('POPULAR', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: primary)),
                                              ),
                                            ],
                                          ],
                                        ),
                                        const SizedBox(height: 6),
                                        Text('${p['description'] ?? ''}', style: GoogleFonts.dmSans(fontSize: 12.5, color: muted)),
                                        const SizedBox(height: 16),
                                        Text(
                                          '₹$displayFee / mo',
                                          style: GoogleFonts.outfit(fontSize: 28, fontWeight: FontWeight.w800, color: primary),
                                        ),
                                        Text('Up to ${p['max_institutes']} institutes under partner', style: GoogleFonts.dmSans(fontSize: 12, color: muted)),
                                        const Divider(height: 22),
                                        for (final f in feats)
                                          Padding(
                                            padding: const EdgeInsets.only(bottom: 6),
                                            child: Row(
                                              children: [
                                                Icon(Icons.check_circle_rounded, size: 16, color: primary),
                                                const SizedBox(width: 8),
                                                Expanded(child: Text(f, style: GoogleFonts.dmSans(fontSize: 13))),
                                              ],
                                            ),
                                          ),
                                        const SizedBox(height: 12),
                                        SizedBox(
                                          width: double.infinity,
                                          child: isGrowth
                                              ? FilledButton(
                                                  onPressed: () {
                                                    setState(() => _inquiryType = 'partnership');
                                                    _msgCtrl.text = 'Interested in ${p['name']} licensing (${_annualBilling ? "Annual" : "Monthly"}).';
                                                    _scrollTo(_contactKey);
                                                  },
                                                  child: const Text('Apply as Partner'),
                                                )
                                              : OutlinedButton(
                                                  onPressed: () {
                                                    setState(() => _inquiryType = 'partnership');
                                                    _msgCtrl.text = 'Interested in ${p['name']} licensing.';
                                                    _scrollTo(_contactKey);
                                                  },
                                                  child: const Text('Request Plan'),
                                                ),
                                        ),
                                      ],
                                    ),
                                  );
                                }).toList(),
                              );
                            },
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 36),

                    // 6. CONTACT & PARTNERSHIP INQUIRY
                    Container(
                      key: _contactKey,
                      padding: const EdgeInsets.all(24),
                      decoration: BoxDecoration(
                        color: surface,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: border),
                      ),
                      child: LayoutBuilder(
                        builder: (context, c) {
                          final wide = c.maxWidth >= 820;
                          final infoCol = Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('SHAMI INNOVATION AND TECHNOLOGIES LLP',
                                  style: GoogleFonts.dmSans(fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 1.1, color: primary)),
                              const SizedBox(height: 6),
                              Text('Start a Project or Partnership', style: GoogleFonts.outfit(fontSize: 22, fontWeight: FontWeight.w800)),
                              const SizedBox(height: 10),
                              Text(
                                'Connect directly with our founding engineering and B2B partner desk in Greater Noida.',
                                style: GoogleFonts.dmSans(fontSize: 13.5, color: muted, height: 1.5),
                              ),
                              const SizedBox(height: 18),
                              _ContactTile(Icons.verified_outlined, 'MCA LLPIN: ABZ-3395', 'Verified Indian Technology LLP'),
                              const SizedBox(height: 10),
                              _ContactTile(Icons.location_on_outlined, 'Greater Noida, Uttar Pradesh', 'Plot No. 37 Dayanatpur Jewar, UP 203135'),
                              const SizedBox(height: 10),
                              _ContactTile(Icons.email_outlined, 'info@shamiit.com / partners@shamiit.com', 'Average response < 4 business hours'),
                            ],
                          );
                          final formCol = Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Wrap(
                                spacing: 12,
                                runSpacing: 12,
                                children: [
                                  SizedBox(width: 240, child: TextField(controller: _nameCtrl, decoration: const InputDecoration(labelText: 'Full Name *'))),
                                  SizedBox(width: 240, child: TextField(controller: _emailCtrl, decoration: const InputDecoration(labelText: 'Work Email *'))),
                                  SizedBox(width: 240, child: TextField(controller: _companyCtrl, decoration: const InputDecoration(labelText: 'Organization / Company'))),
                                  SizedBox(
                                    width: 240,
                                    child: AppSearchableDropdownFormField<String>.fromMenuItems(
                                      value: _inquiryTypes.any((e) => e['code'] == _inquiryType)
                                          ? _inquiryType
                                          : _inquiryTypes.first['code'],
                                      labelText: 'Inquiry Type',
                                      items: _inquiryTypes
                                          .map((t) => DropdownMenuItem<String>(
                                                value: t['code'],
                                                child: Text(t['label'] ?? t['code']!),
                                              ))
                                          .toList(),
                                      onChanged: (v) => setState(() => _inquiryType = v ?? _inquiryType),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 12),
                              TextField(
                                controller: _msgCtrl,
                                maxLines: 3,
                                decoration: const InputDecoration(labelText: 'Requirements & Expected Scale *'),
                              ),
                              const SizedBox(height: 14),
                              Align(
                                alignment: Alignment.centerLeft,
                                child: FilledButton.icon(
                                  onPressed: _submitting ? null : _sendInquiry,
                                  icon: const Icon(Icons.send_rounded, size: 17),
                                  label: Text(_submitting ? 'Sending...' : 'Submit Inquiry'),
                                ),
                              ),
                            ],
                          );

                          if (wide) {
                            return Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(flex: 5, child: infoCol),
                                const SizedBox(width: 28),
                                Expanded(flex: 7, child: formCol),
                              ],
                            );
                          }
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [infoCol, const SizedBox(height: 22), formCol],
                          );
                        },
                      ),
                    ),

                    const SizedBox(height: 28),
                    Center(
                      child: Text(
                        '© 2026 Shami Innovation and Technologies LLP (SHAMIIT) • Master Partner Control Plane',
                        textAlign: TextAlign.center,
                        style: GoogleFonts.dmSans(fontSize: 12, color: muted),
                      ),
                    ),
                    const SizedBox(height: 64),
                  ],
                ),
              ),
            ),
          ),

          // FLOATING SHAMI AI CONCIERGE
          Positioned(
            right: 20,
            bottom: 20,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                if (_chatOpen)
                  Container(
                    width: width < 420 ? width - 32 : 390,
                    height: 470,
                    margin: const EdgeInsets.only(bottom: 12),
                    decoration: BoxDecoration(
                      color: surface,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: primary.withValues(alpha: 0.4)),
                      boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.2), blurRadius: 24)],
                    ),
                    child: Column(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                          decoration: BoxDecoration(
                            color: primary,
                            borderRadius: const BorderRadius.vertical(top: Radius.circular(17)),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                _handoverStatus == 'AGENT_JOINED' ? Icons.support_agent_rounded : Icons.smart_toy_rounded,
                                color: Colors.white,
                                size: 18,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      _handoverStatus == 'AGENT_JOINED'
                                          ? '${_assignedAgentName ?? 'SHAMIIT Engineer'} (Live)'
                                          : (_handoverStatus == 'QUEUED' ? 'Connecting to Engineer...' : 'Shami AI & Live Concierge'),
                                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 13),
                                    ),
                                    Text(
                                      _handoverStatus == 'AGENT_JOINED'
                                          ? 'Human agent active • AI paused'
                                          : 'Ask AI or request human engineering help',
                                      style: const TextStyle(color: Colors.white70, fontSize: 10.5),
                                    ),
                                  ],
                                ),
                              ),
                              IconButton(
                                tooltip: 'Your Contact Details',
                                padding: EdgeInsets.zero,
                                constraints: const BoxConstraints(),
                                icon: Icon(_showContactForm ? Icons.expand_less_rounded : Icons.person_outline_rounded, color: Colors.white, size: 18),
                                onPressed: () => setState(() => _showContactForm = !_showContactForm),
                              ),
                              const SizedBox(width: 8),
                              if (_handoverStatus != 'AGENT_JOINED' && _handoverStatus != 'QUEUED')
                                Tooltip(
                                  message: 'Talk to Live Agent',
                                  child: InkWell(
                                    onTap: _requestHumanAgent,
                                    borderRadius: BorderRadius.circular(8),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                                      decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.2), borderRadius: BorderRadius.circular(8)),
                                      child: const Text('Live Agent', style: TextStyle(color: Colors.white, fontSize: 10.5, fontWeight: FontWeight.w700)),
                                    ),
                                  ),
                                ),
                              const SizedBox(width: 6),
                              IconButton(
                                padding: EdgeInsets.zero,
                                constraints: const BoxConstraints(),
                                icon: const Icon(Icons.close_rounded, color: Colors.white, size: 18),
                                onPressed: () {
                                  _chatPollTimer?.cancel();
                                  setState(() => _chatOpen = false);
                                },
                              ),
                            ],
                          ),
                        ),
                        if (_showContactForm || _convId == null)
                          Container(
                            padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
                            decoration: BoxDecoration(
                              color: isDark ? const Color(0xFF111827) : const Color(0xFFF8FAFC),
                              border: Border(bottom: BorderSide(color: border)),
                            ),
                            child: Column(
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: TextField(
                                        controller: _chatNameCtrl,
                                        decoration: const InputDecoration(hintText: 'Your Name', isDense: true, contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 7)),
                                        style: const TextStyle(fontSize: 12),
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: TextField(
                                        controller: _chatPhoneCtrl,
                                        decoration: const InputDecoration(hintText: 'Phone / WhatsApp', isDense: true, contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 7)),
                                        style: const TextStyle(fontSize: 12),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Row(
                                  children: [
                                    Expanded(
                                      child: TextField(
                                        controller: _chatEmailCtrl,
                                        decoration: const InputDecoration(hintText: 'Work Email (for follow-up)', isDense: true, contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 7)),
                                        style: const TextStyle(fontSize: 12),
                                      ),
                                    ),
                                    if (_showContactForm) ...[
                                      const SizedBox(width: 6),
                                      TextButton(
                                        onPressed: () => setState(() => _showContactForm = false),
                                        child: const Text('Done', style: TextStyle(fontSize: 11.5)),
                                      ),
                                    ],
                                  ],
                                ),
                              ],
                            ),
                          ),
                        Expanded(
                          child: ListView.builder(
                            controller: _chatScrollCtrl,
                            padding: const EdgeInsets.all(12),
                            itemCount: _chatMsgs.length,
                            itemBuilder: (_, i) {
                              final m = _chatMsgs[i];
                              final role = (m['role'] ?? 'ai').toLowerCase();
                              final isUser = role == 'visitor';
                              final isAgent = role == 'agent';
                              final isSys = role == 'system';
                              if (isSys) {
                                return Center(
                                  child: Container(
                                    margin: const EdgeInsets.symmetric(vertical: 6),
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                    decoration: BoxDecoration(color: border.withValues(alpha: 0.5), borderRadius: BorderRadius.circular(12)),
                                    child: Text(m['text'] ?? '', textAlign: TextAlign.center, style: TextStyle(fontSize: 10.5, color: muted)),
                                  ),
                                );
                              }
                              return Align(
                                alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
                                child: Container(
                                  constraints: const BoxConstraints(maxWidth: 295),
                                  margin: const EdgeInsets.only(bottom: 8),
                                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                                  decoration: BoxDecoration(
                                    color: isUser
                                        ? primary.withValues(alpha: 0.16)
                                        : isAgent
                                            ? const Color(0xFF10B981).withValues(alpha: 0.14)
                                            : (isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9)),
                                    border: isAgent ? Border.all(color: const Color(0xFF10B981).withValues(alpha: 0.45)) : null,
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      if (!isUser)
                                        Padding(
                                          padding: const EdgeInsets.only(bottom: 3),
                                          child: Text(
                                            isAgent
                                                ? '${m['sender_name'] ?? 'SHAMIIT Engineer'} • Live Agent'
                                                : (m['sender_name'] ?? 'Shami AI Concierge'),
                                            style: TextStyle(
                                              fontSize: 10,
                                              fontWeight: FontWeight.w800,
                                              color: isAgent ? const Color(0xFF059669) : primary,
                                            ),
                                          ),
                                        ),
                                      Text(m['text'] ?? '', style: const TextStyle(fontSize: 12.5)),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.all(8),
                          child: Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: _chatCtrl,
                                  onSubmitted: (_) => _sendChat(),
                                  decoration: InputDecoration(
                                    hintText: _handoverStatus == 'AGENT_JOINED'
                                        ? 'Reply to live agent...'
                                        : 'Ask Shami AI or type message...',
                                    isDense: true,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              IconButton.filled(
                                onPressed: _chatSending ? null : () => _sendChat(),
                                icon: _chatSending
                                    ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                                    : const Icon(Icons.send_rounded, size: 17),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                FloatingActionButton.extended(
                  onPressed: () {
                    setState(() => _chatOpen = !_chatOpen);
                    if (_chatOpen && _convId != null) {
                      _pollChatMessages();
                      _startChatPolling();
                    } else {
                      _chatPollTimer?.cancel();
                    }
                  },
                  icon: Icon(_chatOpen ? Icons.close_rounded : Icons.smart_toy_rounded),
                  label: Text(_chatOpen ? 'Close Chat' : 'Ask Partner AI Concierge'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _HeroPill extends StatelessWidget {
  final String text;
  final Color color;
  const _HeroPill(this.text, this.color);

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Text(text, style: GoogleFonts.dmSans(fontSize: 10.5, fontWeight: FontWeight.w700, color: Colors.white)),
    );
  }
}

class _HeroStat extends StatelessWidget {
  final String val;
  final String label;
  const _HeroStat(this.val, this.label);

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(val, style: GoogleFonts.outfit(fontSize: 22, fontWeight: FontWeight.w800, color: const Color(0xFF6EE7B7))),
        Text(label, style: GoogleFonts.dmSans(fontSize: 12, color: const Color(0xFF94A3B8))),
      ],
    );
  }
}

class _SectionHeader extends StatelessWidget {
  final String eyebrow;
  final String title;
  final String subtitle;
  final Color primary;
  const _SectionHeader({required this.eyebrow, required this.title, required this.subtitle, required this.primary});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(eyebrow, style: GoogleFonts.dmSans(fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 1.2, color: primary)),
        const SizedBox(height: 4),
        Text(title, style: GoogleFonts.outfit(fontSize: 24, fontWeight: FontWeight.w800)),
        const SizedBox(height: 4),
        Text(
          subtitle,
          style: GoogleFonts.dmSans(fontSize: 13.5, color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF475569)),
        ),
      ],
    );
  }
}

class _ContactTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String sub;
  const _ContactTile(this.icon, this.title, this.sub);

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    return Row(
      children: [
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(color: primary.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(10)),
          child: Icon(icon, size: 18, color: primary),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
              Text(sub, style: const TextStyle(fontSize: 12, color: Color(0xFF64748B))),
            ],
          ),
        ),
      ],
    );
  }
}
