import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shamiit_core/services/master_api_service.dart';
import 'package:shamiit_core/services/system_lookup_service.dart';
import 'package:shamiit_core/widgets/dropdowns/dropdowns.dart'
    show AppSearchableDropdownFormField;

import 'public_website_provider.dart';
import 'widgets/shamiit_design_tokens.dart';
import 'widgets/shamiit_public_scaffold.dart';

// ---------------------------------------------------------------------------
// 1. CAREERS SCREEN (/careers)
// ---------------------------------------------------------------------------

class CareersScreen extends ConsumerStatefulWidget {
  final String? initialJobSlug;

  const CareersScreen({super.key, this.initialJobSlug});

  @override
  ConsumerState<CareersScreen> createState() => _CareersScreenState();
}

class _CareersScreenState extends ConsumerState<CareersScreen> {
  final _jobsKey = GlobalKey();
  final _lifeKey = GlobalKey();
  final _searchCtrl = TextEditingController();

  bool _loading = true;
  bool _handledInitialSlug = false;
  List<Map<String, dynamic>> _jobs = [];
  String _selectedDept = 'All';

  @override
  void initState() {
    super.initState();
    _loadJobs();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadJobs({bool refreshCms = false}) async {
    setState(() => _loading = true);
    if (refreshCms) {
      await ref.read(publicWebsiteProvider.notifier).refresh();
    }
    try {
      final res =
          await MasterApiService().get('/api/public/careers/jobs?page_size=50');
      final list = (res['data'] as List<dynamic>? ?? [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      if (!mounted) return;
      setState(() {
        _jobs = list;
        _loading = false;
      });
      _maybeOpenInitialJob(list);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _jobs = [];
        _loading = false;
      });
    }
  }

  void _maybeOpenInitialJob(List<Map<String, dynamic>> list) {
    if (_handledInitialSlug) return;
    final target = (widget.initialJobSlug ?? '').trim().toLowerCase();
    if (target.isEmpty) return;
    _handledInitialSlug = true;
    for (final j in list) {
      final slug = '${j['slug'] ?? ''}'.trim().toLowerCase();
      final id = '${j['id'] ?? ''}'.trim().toLowerCase();
      final code = '${j['job_code'] ?? ''}'.trim().toLowerCase();
      if (slug == target || id == target || code == target) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _openJobApplyDialog(j);
        });
        return;
      }
    }
  }

  void _openJobApplyDialog(Map<String, dynamic> job) {
    showDialog<void>(
      context: context,
      builder: (_) => _JobApplicationDialog(job: job),
    );
  }

  Future<void> _openTrackApplicationDialog() async {
    final refCtrl = TextEditingController();
    final emailCtrl = TextEditingController();
    bool busy = false;
    String? errorMsg;
    Map<String, dynamic>? result;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: const Text('Track Your Job Application'),
          content: SizedBox(
            width: 440,
            child: SingleChildScrollView(
              padding: const EdgeInsets.only(top: 8),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: refCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Application Reference *',
                      hintText: 'e.g. APP-2026-0001',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: emailCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Registered Email Address *',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  if (errorMsg != null) ...[
                    const SizedBox(height: 10),
                    Text(errorMsg!, style: const TextStyle(color: Color(0xFFDC2626), fontSize: 12.5)),
                  ],
                  if (result != null) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: ShamiitPalette.softBg,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: ShamiitPalette.borderLight),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('${result!['job_title'] ?? ''}', style: const TextStyle(fontWeight: FontWeight.w800)),
                          Text('Ref: ${result!['application_reference'] ?? ''} • Candidate: ${result!['candidate_name'] ?? ''}'),
                          const SizedBox(height: 4),
                          Text('Stage: ${result!['current_stage'] ?? 'Applied'} • Status: ${result!['status'] ?? 'Submitted'}', style: const TextStyle(color: ShamiitPalette.violet, fontWeight: FontWeight.w700)),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
            FilledButton(
              onPressed: busy
                  ? null
                  : () async {
                      if (refCtrl.text.trim().isEmpty || emailCtrl.text.trim().isEmpty) {
                        setS(() => errorMsg = 'Both reference ID and email are required.');
                        return;
                      }
                      setS(() { busy = true; errorMsg = null; });
                      try {
                        final r = await MasterApiService().get(
                          '/api/public/website/careers/track',
                          query: {
                            'application_reference': refCtrl.text.trim(),
                            'email': emailCtrl.text.trim(),
                          },
                        );
                        setS(() {
                          result = r['data'] is Map ? Map<String, dynamic>.from(r['data']) : {};
                          busy = false;
                        });
                      } catch (e) {
                        setS(() {
                          errorMsg = e.toString().replaceAll('Exception: ', '');
                          busy = false;
                        });
                      }
                    },
              child: Text(busy ? 'Checking...' : 'Check Status'),
            ),
          ],
        ),
      ),
    );
  }

  IconData _iconForKey(String? raw) {
    switch ((raw ?? '').trim().toLowerCase()) {
      case 'sparkles':
      case 'diamond':
        return Icons.auto_awesome_outlined;
      case 'users':
      case 'groups':
        return Icons.groups_outlined;
      case 'rocket':
      case 'trending_up':
        return Icons.rocket_launch_outlined;
      case 'heart':
      case 'favorite':
        return Icons.favorite_border_rounded;
      case 'laptop':
        return Icons.laptop_mac_rounded;
      case 'layers':
        return Icons.layers_rounded;
      case 'clock':
      case 'schedule':
        return Icons.schedule_rounded;
      case 'award':
        return Icons.workspace_premium_outlined;
      case 'lightbulb':
        return Icons.lightbulb_outline_rounded;
      default:
        return Icons.star_outline_rounded;
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(publicWebsiteProvider);
    final page = data.page('careers');
    final cs = data.careersSettings;
    final sections = (page['sections_json'] is Map)
        ? Map<String, dynamic>.from(page['sections_json'] as Map)
        : <String, dynamic>{};
    final ctaBanner = (sections['cta_banner'] is Map)
        ? Map<String, dynamic>.from(sections['cta_banner'] as Map)
        : <String, dynamic>{};
    final w = MediaQuery.sizeOf(context).width;
    final isWide = w >= 1020;

    final departments = <String>{'All'};
    final rawCmsCats = (cs['categories'] as List<dynamic>? ?? []);
    for (final c in rawCmsCats) {
      final cat = '$c'.trim();
      if (cat.isNotEmpty && cat.toLowerCase() != 'all roles' && cat.toLowerCase() != 'all') {
        departments.add(cat);
      }
    }
    for (final j in _jobs) {
      final dept = '${j['department'] ?? ''}'.trim();
      if (dept.isNotEmpty) departments.add(dept);
    }

    final q = _searchCtrl.text.trim().toLowerCase();
    final filtered = _jobs.where((j) {
      final deptOk =
          _selectedDept == 'All' || '${j['department'] ?? ''}' == _selectedDept;
      if (!deptOk) return false;
      if (q.isEmpty) return true;
      return '${j['job_title'] ?? ''}'.toLowerCase().contains(q) ||
          '${j['department'] ?? ''}'.toLowerCase().contains(q) ||
          '${j['location'] ?? ''}'.toLowerCase().contains(q) ||
          '${j['description'] ?? ''}'.toLowerCase().contains(q);
    }).toList();

    final cmsBenefits = (cs['benefits'] as List<dynamic>? ?? [])
        .whereType<Map>()
        .map((b) => (_iconForKey('${b['icon'] ?? ''}'), '${b['title'] ?? ''}'))
        .where((b) => b.$2.trim().isNotEmpty)
        .toList();

    final benefits = cmsBenefits.isNotEmpty
        ? cmsBenefits
        : const [
            (Icons.laptop_mac_rounded, 'Work on Real Products'),
            (Icons.layers_rounded, 'Learn & UpSkill'),
            (Icons.rocket_launch_outlined, 'Growth Opportunities'),
            (Icons.schedule_rounded, 'Flexible Work Culture'),
            (Icons.groups_outlined, 'Collaborative Environment'),
            (Icons.lightbulb_outline_rounded, 'Innovation Freedom'),
            (Icons.favorite_outline_rounded, 'Work-Life Balance'),
            (Icons.card_giftcard_outlined, 'Employee Benefits'),
          ];

    final cmsStrip = (page['trust_strip'] as List<dynamic>? ?? [])
        .whereType<Map>()
        .map((s) => (
              _iconForKey('${s['icon'] ?? ''}'),
              '${s['title'] ?? ''}',
              '${s['desc'] ?? ''}',
            ))
        .where((s) => s.$2.trim().isNotEmpty)
        .toList();

    final stripItems = cmsStrip.isNotEmpty
        ? cmsStrip
        : const [
            (Icons.diamond_outlined, 'Meaningful Work', 'Build products that create real impact.'),
            (Icons.groups_outlined, 'Collaborative Team', 'Learn, share and grow together.'),
            (Icons.trending_up_rounded, 'Career Growth', 'Clear and merit-based progression.'),
            (Icons.favorite_border_rounded, 'People-First Culture', 'Supportive and inclusive workplace.'),
          ];

    final jobsTitle = '${sections['jobs_title'] ?? 'Open Positions'}'.trim();
    final jobsSubtitle = '${sections['jobs_subtitle'] ?? ''}'.trim();

    return ShamiitPublicScaffold(
      activeNav: 'careers',
      pageKey: 'careers',
      showCtaBanner: ctaBanner['show'] == true,
      child: Column(
        children: [
          ShamiitInnerHero(
            breadcrumbs: const [('Home', '/'), ('Careers', '/careers')],
            title: '${page['hero_title'] ?? 'Build Your Career'}',
            highlight: '${page['hero_highlight'] ?? 'with SHAMIIT'}',
            subtitle:
                '${page['hero_subtitle'] ?? 'Be a part of a team that engineers innovative software, solves real-world problems and creates lasting impact.'}',
            primaryLabel: '${page['primary_cta_label'] ?? 'View Open Positions'}',
            onPrimary: () {
              final ctx = _jobsKey.currentContext;
              if (ctx != null) {
                Scrollable.ensureVisible(ctx,
                    duration: const Duration(milliseconds: 420));
              }
            },
            secondaryLabel: '${page['secondary_cta_label'] ?? 'Life at SHAMIIT'}',
            onSecondary: () {
              final ctx = _lifeKey.currentContext;
              if (ctx != null) {
                Scrollable.ensureVisible(ctx,
                    duration: const Duration(milliseconds: 420));
              }
            },
            heroImageAsset: 'assets/images/hero_careers_3d.jpg',
            stripItems: stripItems,
          ),

          // Life at SHAMIIT + Why Join Us?
          Container(
            key: _lifeKey,
            width: double.infinity,
            color: Colors.white,
            padding: EdgeInsets.symmetric(horizontal: isWide ? 40 : 18, vertical: 52),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1320),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (isWide)
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(flex: 4, child: _cultureVisual()),
                          const SizedBox(width: 26),
                          Expanded(flex: 4, child: _lifeCopy(cs)),
                          const SizedBox(width: 24),
                          Expanded(flex: 5, child: _whyJoinGrid(benefits)),
                        ],
                      )
                    else ...[
                      _lifeCopy(cs),
                      const SizedBox(height: 18),
                      _whyJoinGrid(benefits),
                    ],

                    const SizedBox(height: 48),
                    // Open Positions
                    SizedBox(
                      key: _jobsKey,
                      width: double.infinity,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 12,
                            runSpacing: 12,
                            alignment: WrapAlignment.spaceBetween,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Builder(builder: (_) {
                                    final words = jobsTitle.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
                                    final prefix = words.length > 1 ? '${words.sublist(0, words.length - 1).join(' ')} ' : '';
                                    final last = words.isNotEmpty ? words.last : 'Positions';
                                    return Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        if (prefix.isNotEmpty)
                                          Text(prefix,
                                              style: ShamiitPalette.serif(
                                                  fontSize: isWide ? 34 : 26,
                                                  color: ShamiitPalette.ink)),
                                        GradientText(last,
                                            gradient: ShamiitPalette.textDarkGradient,
                                            style: ShamiitPalette.serif(
                                                fontSize: isWide ? 34 : 26,
                                                fontStyle: FontStyle.italic)),
                                      ],
                                    );
                                  }),
                                  if (jobsSubtitle.isNotEmpty) ...[
                                    const SizedBox(height: 4),
                                    Text(jobsSubtitle,
                                        style: ShamiitPalette.sans(
                                            fontSize: 13.5,
                                            color: ShamiitPalette.inkMuted)),
                                  ],
                                ],
                              ),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  ...departments.map((d) {
                                    final active = _selectedDept == d;
                                    return ChoiceChip(
                                      label: Text(d == 'All' ? 'All Roles' : d),
                                      selected: active,
                                      selectedColor: ShamiitPalette.violet,
                                      backgroundColor: ShamiitPalette.softBg,
                                      labelStyle: ShamiitPalette.sans(
                                        fontSize: 12.2,
                                        fontWeight: FontWeight.w600,
                                        color: active
                                            ? Colors.white
                                            : ShamiitPalette.ink,
                                      ),
                                      onSelected: (_) =>
                                          setState(() => _selectedDept = d),
                                    );
                                  }),
                                  SizedBox(
                                    width: 240,
                                    child: TextField(
                                      controller: _searchCtrl,
                                      onChanged: (_) => setState(() {}),
                                      decoration: InputDecoration(
                                        hintText: 'Search jobs (Engineering, AI...)',
                                        prefixIcon: const Icon(
                                            Icons.search_rounded,
                                            size: 18),
                                        filled: true,
                                        fillColor: ShamiitPalette.softBg,
                                        contentPadding:
                                            const EdgeInsets.symmetric(
                                                horizontal: 12, vertical: 8),
                                        border: OutlineInputBorder(
                                          borderRadius:
                                              BorderRadius.circular(12),
                                          borderSide: const BorderSide(
                                              color:
                                                  ShamiitPalette.borderLight),
                                        ),
                                        enabledBorder: OutlineInputBorder(
                                          borderRadius:
                                              BorderRadius.circular(12),
                                          borderSide: const BorderSide(
                                              color:
                                                  ShamiitPalette.borderLight),
                                        ),
                                      ),
                                    ),
                                  ),
                                  OutlinedButton.icon(
                                    onPressed: _openTrackApplicationDialog,
                                    icon: const Icon(Icons.track_changes_rounded, size: 17),
                                    label: const Text('Track Application'),
                                  ),
                                ],
                              ),
                            ],
                          ),
                          const SizedBox(height: 22),

                          if (_loading)
                            const Padding(
                              padding: EdgeInsets.all(32),
                              child: Center(child: CircularProgressIndicator()),
                            )
                          else if (filtered.isEmpty)
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(28),
                              decoration: BoxDecoration(
                                color: ShamiitPalette.softBg,
                                borderRadius: BorderRadius.circular(18),
                                border: Border.all(
                                    color: ShamiitPalette.borderLight),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      const Icon(Icons.work_outline_rounded,
                                          color: ShamiitPalette.violet),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Text(
                                          _jobs.isEmpty
                                              ? 'No Active Openings Published Right Now'
                                              : 'No Matching Roles Found',
                                          style: ShamiitPalette.sans(
                                              fontSize: 16.5,
                                              fontWeight: FontWeight.w800,
                                              color: ShamiitPalette.ink),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    '${cs['empty_state_message'] ?? 'SHAMIIT publishes live openings directly from our HR Recruitment module. When a new role opens, it appears here automatically with one-click resume submission.'}',
                                    style: ShamiitPalette.sans(
                                        fontSize: 13.8,
                                        color: ShamiitPalette.inkMuted,
                                        height: 1.55),
                                  ),
                                  const SizedBox(height: 16),
                                  Wrap(
                                    spacing: 10,
                                    runSpacing: 8,
                                    children: [
                                      ShamiitGradientButton(
                                        label: 'Share Your Profile via Contact',
                                        route: '/contact',
                                        onPressed: () => context.go('/contact'),
                                      ),
                                      OutlinedButton.icon(
                                        onPressed: () => _loadJobs(refreshCms: true),
                                        icon: const Icon(Icons.refresh_rounded,
                                            size: 16),
                                        label: const Text('Refresh Openings'),
                                      ),
                                      OutlinedButton.icon(
                                        onPressed: _openTrackApplicationDialog,
                                        icon: const Icon(Icons.track_changes_rounded, size: 17),
                                        label: const Text('Track Application'),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            )
                          else
                            LayoutBuilder(
                              builder: (context, constraints) {
                                final cols = constraints.maxWidth >= 1120
                                    ? 4
                                    : (constraints.maxWidth >= 660 ? 2 : 1);
                                const gap = 16.0;
                                final cw =
                                    (constraints.maxWidth - gap * (cols - 1)) /
                                        cols;
                                return Wrap(
                                  spacing: gap,
                                  runSpacing: gap,
                                  children: filtered.map((job) {
                                    return SizedBox(
                                      width: cw,
                                      child: InkWell(
                                        borderRadius: BorderRadius.circular(18),
                                        onTap: () => _openJobApplyDialog(job),
                                        child: Container(
                                          padding: const EdgeInsets.all(20),
                                          decoration: BoxDecoration(
                                            color: ShamiitPalette.softBg,
                                            borderRadius:
                                                BorderRadius.circular(18),
                                            border: Border.all(
                                                color:
                                                    ShamiitPalette.borderLight),
                                          ),
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Container(
                                                width: 40,
                                                height: 40,
                                                decoration: BoxDecoration(
                                                  color: Colors.white,
                                                  borderRadius:
                                                      BorderRadius.circular(11),
                                                ),
                                                child: const Icon(
                                                    Icons.code_rounded,
                                                    color:
                                                        ShamiitPalette.violet),
                                              ),
                                              const SizedBox(height: 12),
                                              Text(
                                                '${job['job_title'] ?? ''}',
                                                style: ShamiitPalette.sans(
                                                    fontSize: 16,
                                                    fontWeight: FontWeight.w800,
                                                    color: ShamiitPalette.ink),
                                              ),
                                              const SizedBox(height: 8),
                                              Wrap(
                                                spacing: 6,
                                                runSpacing: 6,
                                                children: [
                                                  if ('${job['department'] ?? ''}'
                                                      .isNotEmpty)
                                                    _pill(
                                                        '${job['department']}'),
                                                  if ('${job['experience_required'] ?? ''}'
                                                      .isNotEmpty)
                                                    _pill(
                                                        '${job['experience_required']}'),
                                                ],
                                              ),
                                              const SizedBox(height: 12),
                                              Text(
                                                '${job['location'] ?? 'Greater Noida, India'} • ${job['employment_type'] ?? 'Full-time'}',
                                                style: ShamiitPalette.sans(
                                                    fontSize: 12,
                                                    color:
                                                        ShamiitPalette.inkMuted),
                                              ),
                                              const SizedBox(height: 12),
                                              Row(
                                                children: [
                                                  Text(
                                                    'View & Apply',
                                                    style: ShamiitPalette.sans(
                                                        fontSize: 12.8,
                                                        fontWeight:
                                                            FontWeight.w700,
                                                        color: ShamiitPalette
                                                            .violet),
                                                  ),
                                                  const SizedBox(width: 4),
                                                  const Icon(
                                                      Icons
                                                          .arrow_forward_rounded,
                                                      size: 14,
                                                      color: ShamiitPalette
                                                          .violet),
                                                ],
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    );
                                  }).toList(),
                                );
                              },
                            ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 44),
                    // Bottom banner matching reference PNG
                    Container(
                      width: double.infinity,
                      padding: EdgeInsets.symmetric(
                          horizontal: isWide ? 36 : 20, vertical: 26),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [
                            Color(0xFF4C1D95),
                            Color(0xFF6D28D9),
                            Color(0xFF5B21B6),
                          ],
                        ),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 18,
                        runSpacing: 14,
                        children: [
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Don’t see a suitable role?',
                                  style: ShamiitPalette.serif(
                                      fontSize: isWide ? 24 : 20,
                                      color: Colors.white)),
                              const SizedBox(height: 4),
                              Text(
                                'We’re always interested in talented engineers and designers. Reach out with your portfolio.',
                                style: ShamiitPalette.sans(
                                    fontSize: 13.2,
                                    color: const Color(0xFFE9D5FF)),
                              ),
                            ],
                          ),
                          ShamiitRouteLink(
                            route: '/contact',
                            child: ElevatedButton.icon(
                              onPressed: () => context.go('/contact'),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: Colors.white,
                                foregroundColor: ShamiitPalette.ink,
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 20, vertical: 14),
                                shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12)),
                              ),
                              icon: const Icon(Icons.upload_file_rounded,
                                  size: 17),
                              label: const Text('Send Your Resume ->',
                                  style: TextStyle(fontWeight: FontWeight.w700)),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _cultureVisual() {
    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: Container(
        height: 220,
        color: ShamiitPalette.navy,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Image.asset('assets/images/shamiit_studio_interior_3d.jpg',
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => Image.asset(
                      'assets/images/hero_ecosystem_3d.jpg',
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                    )),
            Container(
              alignment: Alignment.bottomLeft,
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    Colors.transparent,
                    const Color(0xFF080D22).withValues(alpha: 0.85),
                  ],
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                ),
              ),
              child: Text('SHAMIIT Engineering Studio',
                  style: ShamiitPalette.serif(fontSize: 19, color: Colors.white)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _lifeCopy(Map<String, dynamic> cs) {
    final cultureTitle = '${cs['culture_title'] ?? 'Life at SHAMIIT'}'.trim();
    final words = cultureTitle.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    final prefix = words.length > 1 ? '${words.sublist(0, words.length - 1).join(' ')} ' : '';
    final last = words.isNotEmpty ? words.last : 'SHAMIIT';
    final cultureBody = '${cs['culture_body'] ?? cs['culture_intro'] ?? 'We believe great software comes from empowered builders. At SHAMIIT, you work directly on real products spanning SaaS ERP, mobile engineering, cloud infrastructure and AI workflows in a culture of high ownership.'}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (prefix.isNotEmpty)
              Text(prefix,
                  style: ShamiitPalette.serif(
                      fontSize: 28, color: ShamiitPalette.ink)),
            GradientText(last,
                gradient: ShamiitPalette.textDarkGradient,
                style: ShamiitPalette.serif(
                    fontSize: 28, fontStyle: FontStyle.italic)),
          ],
        ),
        const SizedBox(height: 10),
        Text(
          cultureBody,
          style: ShamiitPalette.sans(
              fontSize: 14, color: ShamiitPalette.inkMuted, height: 1.65),
        ),
      ],
    );
  }

  Widget _whyJoinGrid(List<(IconData, String)> benefits) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: const Color(0xFFF5F3FF),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: ShamiitPalette.violet.withValues(alpha: 0.14)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Why Join Us?',
              style: ShamiitPalette.sans(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: ShamiitPalette.ink)),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, constraints) {
              final cols = constraints.maxWidth >= 440 ? 4 : 2;
              const gap = 10.0;
              final cw = (constraints.maxWidth - gap * (cols - 1)) / cols;
              return Wrap(
                spacing: gap,
                runSpacing: gap,
                children: benefits
                    .map((b) => SizedBox(
                          width: cw,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 12),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(12),
                              border:
                                  Border.all(color: ShamiitPalette.borderLight),
                            ),
                            child: Column(
                              children: [
                                Icon(b.$1,
                                    size: 20, color: ShamiitPalette.violet),
                                const SizedBox(height: 6),
                                Text(
                                  b.$2,
                                  textAlign: TextAlign.center,
                                  style: ShamiitPalette.sans(
                                      fontSize: 11.2,
                                      fontWeight: FontWeight.w700,
                                      color: ShamiitPalette.ink),
                                ),
                              ],
                            ),
                          ),
                        ))
                    .toList(),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _pill(String label) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: ShamiitPalette.borderLight),
      ),
      child: Text(label,
          style: ShamiitPalette.sans(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: ShamiitPalette.violet)),
    );
  }
}

class _JobApplicationDialog extends StatefulWidget {
  final Map<String, dynamic> job;

  const _JobApplicationDialog({required this.job});

  @override
  State<_JobApplicationDialog> createState() => _JobApplicationDialogState();
}

class _JobApplicationDialogState extends State<_JobApplicationDialog> {
  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _locationCtrl = TextEditingController();
  final _expCtrl = TextEditingController(text: '0');
  final _coverCtrl = TextEditingController();

  String? _resumeUrl;
  String? _resumeName;
  bool _uploading = false;
  bool _submitting = false;
  String? _refNo;
  String? _error;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _emailCtrl.dispose();
    _phoneCtrl.dispose();
    _locationCtrl.dispose();
    _expCtrl.dispose();
    _coverCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickAndUploadResume() async {
    final res = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['pdf', 'doc', 'docx'],
      withData: true,
    );
    if (res == null || res.files.isEmpty) return;
    final file = res.files.first;
    final bytes = file.bytes;
    if (bytes == null || bytes.isEmpty) return;
    setState(() {
      _uploading = true;
      _error = null;
    });
    try {
      final uploadRes = await MasterApiService().uploadBytes(
        '/api/public/careers/upload-resume',
        bytes: bytes,
        filename: file.name,
      );
      final d = uploadRes['data'] as Map<String, dynamic>? ?? {};
      if (!mounted) return;
      setState(() {
        _resumeUrl = '${d['resume_url'] ?? ''}';
        _resumeName = file.name;
        _uploading = false;
      });
    } on MasterApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _uploading = false;
        _error = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _uploading = false;
        _error = 'Resume upload failed. Upload PDF, DOC, or DOCX under 10 MB.';
      });
    }
  }

  Future<void> _submit() async {
    if (_submitting) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;
    if (_resumeUrl == null || _resumeUrl!.isEmpty) {
      setState(() => _error = 'Please upload your resume (PDF, DOC or DOCX).');
      return;
    }
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      final res = await MasterApiService().post('/api/public/careers/apply', {
        'job_id': '${widget.job['id']}',
        'full_name': _nameCtrl.text.trim(),
        'email': _emailCtrl.text.trim(),
        'phone': _phoneCtrl.text.trim(),
        'current_location': _locationCtrl.text.trim(),
        'total_experience': double.tryParse(_expCtrl.text.trim()) ?? 0.0,
        'resume_url': _resumeUrl,
        'cover_letter': _coverCtrl.text.trim(),
      });
      final d = res['data'] as Map<String, dynamic>? ?? {};
      if (!mounted) return;
      setState(() {
        _refNo = '${d['application_reference'] ?? d['reference_number'] ?? d['application_id'] ?? 'Submitted'}';
        _submitting = false;
      });
    } on MasterApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _error = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _error = 'Application submission failed. Please retry.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final job = widget.job;
    return Dialog(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640, maxHeight: 740),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('${job['job_title'] ?? ''}',
                              style: ShamiitPalette.serif(
                                  fontSize: 24, color: ShamiitPalette.ink)),
                          Text(
                            '${job['department'] ?? ''} • ${job['location'] ?? ''} • ${job['employment_type'] ?? ''}',
                            style: ShamiitPalette.sans(
                                fontSize: 12.8, color: ShamiitPalette.inkMuted),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
                if ('${job['description'] ?? ''}'.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Text('${job['description']}',
                      style: ShamiitPalette.sans(
                          fontSize: 13.5, color: ShamiitPalette.inkMuted)),
                ],
                const Divider(height: 28),
                if (_refNo != null)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: const Color(0xFFECFDF5),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: const Color(0xFFA7F3D0)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(Icons.check_circle_rounded, color: Color(0xFF15803D), size: 20),
                            const SizedBox(width: 8),
                            Expanded(
                              child: SelectableText(
                                'Application Submitted (Ref: $_refNo)',
                                style: ShamiitPalette.sans(
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.w800,
                                    color: const Color(0xFF15803D)),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Our HR & Engineering team will review your resume shortly. Keep Ref "$_refNo" handy to check live progress anytime using "Track Application".',
                          style: ShamiitPalette.sans(
                              fontSize: 13, color: const Color(0xFF166534), height: 1.45),
                        ),
                      ],
                    ),
                  )
                else ...[
                  if (_error != null)
                    Container(
                      width: double.infinity,
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFEF2F2),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(_error!,
                          style: ShamiitPalette.sans(
                              fontSize: 12.5, color: const Color(0xFFB91C1C))),
                    ),
                  TextFormField(
                    controller: _nameCtrl,
                    decoration:
                        const InputDecoration(labelText: 'Full Name *'),
                    validator: (v) =>
                        (v == null || v.trim().length < 2) ? 'Required' : null,
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: _emailCtrl,
                    decoration:
                        const InputDecoration(labelText: 'Email Address *'),
                    validator: (v) =>
                        (v == null || !v.contains('@')) ? 'Valid email required' : null,
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: _phoneCtrl,
                    decoration:
                        const InputDecoration(labelText: 'Phone Number *'),
                    validator: (v) =>
                        (v == null || v.trim().length < 7) ? 'Phone required' : null,
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextFormField(
                          controller: _locationCtrl,
                          decoration: const InputDecoration(
                              labelText: 'Current City'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextFormField(
                          controller: _expCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                              labelText: 'Experience (Years)'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: _coverCtrl,
                    maxLines: 3,
                    decoration: const InputDecoration(
                        labelText: 'Why SHAMIIT / Portfolio Links'),
                  ),
                  const SizedBox(height: 14),
                  OutlinedButton.icon(
                    onPressed: _uploading ? null : _pickAndUploadResume,
                    icon: const Icon(Icons.upload_file_rounded),
                    label: Text(_uploading
                        ? 'Uploading Resume...'
                        : (_resumeName != null
                            ? 'Uploaded: $_resumeName'
                            : 'Upload Resume (PDF/DOC/DOCX) *')),
                  ),
                  const SizedBox(height: 18),
                  Align(
                    alignment: Alignment.centerRight,
                    child: ShamiitGradientButton(
                      label: _submitting ? 'Submitting...' : 'Submit Application',
                      onPressed: _submit,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 2. START A PROJECT SCREEN (/start-a-project)
// ---------------------------------------------------------------------------

class StartProjectScreen extends ConsumerStatefulWidget {
  const StartProjectScreen({super.key});

  @override
  ConsumerState<StartProjectScreen> createState() => _StartProjectScreenState();
}

class _StartProjectScreenState extends ConsumerState<StartProjectScreen> {
  final _formKey = GlobalKey<FormState>();
  final _processKey = GlobalKey();
  final _nameCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _companyCtrl = TextEditingController();
  final _detailsCtrl = TextEditingController();

  String _projectType = 'Custom Software Development';
  String _timeline = '1 - 3 Months';
  String _budget = 'To Be Discussed';
  final List<Map<String, dynamic>> _attachments = [];

  bool _uploading = false;
  bool _submitting = false;
  String? _refNo;
  String? _errorText;

  static const _defaultTypes = [
    'Custom Software Development',
    'Web & Mobile Application',
    'AI Agents & Workflow Automation',
    'ERP & Enterprise Platform',
    'SaaS Digital Product',
    'Application Modernization',
    'UI/UX Design & Digital Growth',
  ];

  static const _defaultTimelines = [
    'Immediate (< 1 Month)',
    '1 - 3 Months',
    '3 - 6 Months',
    '6+ Months / Phased Rollout',
    'Exploratory / Discovery',
  ];

  static const _defaultBudgets = [
    'To Be Discussed',
    'Under ₹5L / \$6K',
    '₹5L - ₹15L / \$6K - \$18K',
    '₹15L - ₹40L / \$18K - \$50K',
    '₹40L+ / Enterprise Scope',
  ];

  List<String> _types = List<String>.from(_defaultTypes);
  List<String> _timelines = List<String>.from(_defaultTimelines);
  List<String> _budgets = List<String>.from(_defaultBudgets);

  @override
  void initState() {
    super.initState();
    _loadPublicDropdowns();
  }

  Future<void> _loadPublicDropdowns() async {
    final results = await Future.wait([
      SystemLookupService.instance.getLabels('ENQUIRY_PROJECT_TYPE', isPublic: true, fallback: _defaultTypes),
      SystemLookupService.instance.getLabels('ENQUIRY_TIMELINE', isPublic: true, fallback: _defaultTimelines),
      SystemLookupService.instance.getLabels('ENQUIRY_BUDGET_RANGE', isPublic: true, fallback: _defaultBudgets),
    ]);
    if (!mounted) return;
    setState(() {
      if (results[0].isNotEmpty) {
        _types = results[0];
        if (!_types.contains(_projectType)) _projectType = _types.first;
      }
      if (results[1].isNotEmpty) {
        _timelines = results[1];
        if (!_timelines.contains(_timeline)) _timeline = _timelines.first;
      }
      if (results[2].isNotEmpty) {
        _budgets = results[2];
        if (!_budgets.contains(_budget)) _budget = _budgets.first;
      }
    });
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _emailCtrl.dispose();
    _phoneCtrl.dispose();
    _companyCtrl.dispose();
    _detailsCtrl.dispose();
    super.dispose();
  }

  Future<void> _attachFile() async {
    if (_attachments.length >= 3 || _uploading) return;
    final res = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['pdf', 'doc', 'docx', 'png', 'jpg', 'jpeg', 'zip', 'txt'],
      withData: true,
    );
    if (res == null || res.files.isEmpty) return;
    final file = res.files.first;
    final bytes = file.bytes;
    if (bytes == null || bytes.isEmpty) return;
    setState(() {
      _uploading = true;
      _errorText = null;
    });
    try {
      final up = await MasterApiService().uploadBytes(
        '/api/public/website/project-enquiry/upload',
        bytes: bytes,
        filename: file.name,
      );
      final d = up['data'] as Map<String, dynamic>? ?? {};
      if (!mounted) return;
      setState(() {
        _attachments.add(d);
        _uploading = false;
      });
    } on MasterApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _uploading = false;
        _errorText = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _uploading = false;
        _errorText = 'Could not upload attachment (max 10 MB, PDF/DOC/Images/ZIP).';
      });
    }
  }

  Future<void> _submit() async {
    if (_submitting) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() {
      _submitting = true;
      _errorText = null;
    });
    try {
      final res = await MasterApiService()
          .post('/api/public/website/project-enquiry', {
        'full_name': _nameCtrl.text.trim(),
        'email': _emailCtrl.text.trim(),
        'phone': _phoneCtrl.text.trim(),
        'company_name': _companyCtrl.text.trim(),
        'project_type': _projectType,
        'estimated_timeline': _timeline,
        'budget_range': _budget,
        'project_details': _detailsCtrl.text.trim(),
        'attachments': _attachments,
      });
      final d = res['data'] as Map<String, dynamic>? ?? {};
      if (!mounted) return;
      setState(() {
        _refNo = '${d['reference_number'] ?? 'SHM-PRJ'}';
        _submitting = false;
      });
      _nameCtrl.clear();
      _emailCtrl.clear();
      _phoneCtrl.clear();
      _companyCtrl.clear();
      _detailsCtrl.clear();
      _attachments.clear();
    } on MasterApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _errorText = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _errorText = 'Could not submit project enquiry right now. Please retry.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(publicWebsiteProvider);
    final rawStartPage = data.page('start-project');
    final page = rawStartPage.isNotEmpty ? rawStartPage : data.page('start-a-project');
    final w = MediaQuery.sizeOf(context).width;
    final isWide = w >= 1040;

    return ShamiitPublicScaffold(
      activeNav: 'start-project',
      pageKey: 'start-project',
      showCtaBanner: false,
      child: Column(
        children: [
          ShamiitInnerHero(
            breadcrumbs: const [('Home', '/'), ('Start a Project', '/start-a-project')],
            title: '${page['hero_title'] ?? 'Start a'}',
            highlight: '${page['hero_highlight'] ?? 'Project'}',
            subtitle:
                '${page['hero_subtitle'] ?? 'Have an idea, requirement or business challenge? Share your structured scope and we will turn it into a scalable solution.'}',
            primaryLabel: 'Discuss Your Idea',
            primaryRoute: '/book-a-meeting',
            onPrimary: () => shamiitSmartNavigate(context, '/book-a-meeting'),
            secondaryLabel: 'How We Work',
            onSecondary: () {
              final ctx = _processKey.currentContext;
              if (ctx != null) {
                Scrollable.ensureVisible(ctx,
                    duration: const Duration(milliseconds: 420));
              }
            },
            heroImageAsset: 'assets/images/hero_start_project_3d.jpg',
            stripItems: const [
              (Icons.rocket_launch_outlined, 'From Idea to Launch', 'End-to-end engineering execution.'),
              (Icons.layers_rounded, 'Right Technology', 'Modern, scalable and secure stack.'),
              (Icons.groups_outlined, 'Dedicated Team', 'Direct collaboration with builders.'),
              (Icons.verified_user_outlined, 'Transparent & Reliable', 'Clear milestones and delivery updates.'),
            ],
          ),

          Container(
            width: double.infinity,
            color: ShamiitPalette.softBg,
            padding: EdgeInsets.symmetric(horizontal: isWide ? 40 : 18, vertical: 52),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1320),
                child: isWide
                    ? Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(flex: 6, child: _buildIntakeForm()),
                          const SizedBox(width: 24),
                          Expanded(flex: 5, child: _buildRightColumn()),
                        ],
                      )
                    : Column(
                        children: [
                          _buildIntakeForm(),
                          const SizedBox(height: 22),
                          _buildRightColumn(),
                        ],
                      ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildIntakeForm() {
    return Container(
      padding: const EdgeInsets.all(28),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: ShamiitPalette.borderLight),
      ),
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text('Tell Us About ',
                    style: ShamiitPalette.serif(
                        fontSize: MediaQuery.sizeOf(context).width >= 600 ? 30 : 23,
                        color: ShamiitPalette.ink)),
                GradientText('Your Project',
                    gradient: ShamiitPalette.textDarkGradient,
                    style: ShamiitPalette.serif(
                        fontSize: MediaQuery.sizeOf(context).width >= 600 ? 30 : 23,
                        fontStyle: FontStyle.italic)),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'Share your structured requirements and optional brief — our engineering team will respond with next steps.',
              style: ShamiitPalette.sans(
                  fontSize: 13.8, color: ShamiitPalette.inkMuted),
            ),
            const SizedBox(height: 20),

            if (_refNo != null)
              Container(
                width: double.infinity,
                margin: const EdgeInsets.only(bottom: 18),
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: const Color(0xFFECFDF5),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0xFF16A34A).withValues(alpha: 0.3)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Project Enquiry Logged (Ref: $_refNo)',
                        style: ShamiitPalette.sans(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w800,
                            color: const Color(0xFF15803D))),
                    const SizedBox(height: 4),
                    Text(
                      'Thank you! Your project specification has been stored securely. You can also book a live discovery call anytime.',
                      style: ShamiitPalette.sans(
                          fontSize: 13, color: const Color(0xFF166534)),
                    ),
                  ],
                ),
              ),

            if (_errorText != null)
              Container(
                width: double.infinity,
                margin: const EdgeInsets.only(bottom: 14),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFFEF2F2),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(_errorText!,
                    style: ShamiitPalette.sans(
                        fontSize: 12.8, color: const Color(0xFFB91C1C))),
              ),

            LayoutBuilder(
              builder: (context, constraints) {
                final twoCol = constraints.maxWidth >= 520;
                final fw = twoCol ? (constraints.maxWidth - 14) / 2 : constraints.maxWidth;
                return Wrap(
                  spacing: 14,
                  runSpacing: 14,
                  children: [
                    SizedBox(
                      width: fw,
                      child: TextFormField(
                        controller: _nameCtrl,
                        decoration: _dec('Full Name *', 'Enter your full name',
                            Icons.person_outline_rounded),
                        validator: (v) => (v == null || v.trim().length < 2)
                            ? 'Full name required'
                            : null,
                      ),
                    ),
                    SizedBox(
                      width: fw,
                      child: TextFormField(
                        controller: _emailCtrl,
                        keyboardType: TextInputType.emailAddress,
                        decoration: _dec('Email Address *', 'Enter your email address',
                            Icons.email_outlined),
                        validator: (v) =>
                            (v == null || !v.contains('@') || !v.contains('.'))
                                ? 'Valid email required'
                                : null,
                      ),
                    ),
                    SizedBox(
                      width: fw,
                      child: TextFormField(
                        controller: _phoneCtrl,
                        keyboardType: TextInputType.phone,
                        decoration: _dec('Phone Number *', 'Enter your phone number',
                            Icons.phone_outlined),
                        validator: (v) => (v == null || v.trim().length < 7)
                            ? 'Phone number required'
                            : null,
                      ),
                    ),
                    SizedBox(
                      width: fw,
                      child: TextFormField(
                        controller: _companyCtrl,
                        decoration: _dec('Company / Organization',
                            'Your company or organization', Icons.apartment_outlined),
                      ),
                    ),
                    SizedBox(
                      width: fw,
                      child: AppSearchableDropdownFormField<String>.fromMenuItems(
                        initialValue: _projectType,
                        decoration: _dec('Project Type *', 'Select project type',
                            Icons.layers_outlined),
                        items: _types
                            .map((t) => DropdownMenuItem(value: t, child: Text(t)))
                            .toList(),
                        onChanged: (v) {
                          if (v != null) setState(() => _projectType = v);
                        },
                      ),
                    ),
                    SizedBox(
                      width: fw,
                      child: AppSearchableDropdownFormField<String>.fromMenuItems(
                        initialValue: _timeline,
                        decoration: _dec('Estimated Timeline', 'Select timeline',
                            Icons.calendar_today_outlined),
                        items: _timelines
                            .map((t) => DropdownMenuItem(value: t, child: Text(t)))
                            .toList(),
                        onChanged: (v) {
                          if (v != null) setState(() => _timeline = v);
                        },
                      ),
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: 14),
            AppSearchableDropdownFormField<String>.fromMenuItems(
              initialValue: _budget,
              decoration: _dec('Optional Estimated Budget', 'Select budget range',
                  Icons.payments_outlined),
              items: _budgets
                  .map((b) => DropdownMenuItem(value: b, child: Text(b)))
                  .toList(),
              onChanged: (v) {
                if (v != null) setState(() => _budget = v);
              },
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _detailsCtrl,
              maxLines: 4,
              maxLength: 1000,
              decoration: _dec(
                'Project Details *',
                'Describe your idea, requirement, workflows or goals...',
                Icons.edit_note_rounded,
              ),
              validator: (v) => (v == null || v.trim().length < 10)
                  ? 'Please describe your project (min 10 chars)'
                  : null,
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                OutlinedButton.icon(
                  onPressed: _uploading ? null : _attachFile,
                  icon: const Icon(Icons.attach_file_rounded, size: 17),
                  label: Text(_uploading
                      ? 'Uploading...'
                      : 'Attach Brief / Wireframe (${_attachments.length}/3)'),
                ),
                ..._attachments.asMap().entries.map((e) => Chip(
                      label: Text('${e.value['original_name'] ?? 'file'}'),
                      onDeleted: () =>
                          setState(() => _attachments.removeAt(e.key)),
                    )),
              ],
            ),
            const SizedBox(height: 18),
            Wrap(
              spacing: 14,
              runSpacing: 10,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                ShamiitGradientButton(
                  label: _submitting ? 'Submitting...' : 'Submit Project Enquiry',
                  icon: Icons.send_rounded,
                  gradient: const LinearGradient(
                      colors: [Color(0xFF7C3AED), Color(0xFF853BFF)]),
                  onPressed: _submit,
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.lock_outline_rounded,
                        size: 14, color: ShamiitPalette.inkMuted),
                    const SizedBox(width: 6),
                    Text('Your information is secure and confidential.',
                        style: ShamiitPalette.sans(
                            fontSize: 12, color: ShamiitPalette.inkMuted)),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRightColumn() {
    const steps = [
      (Icons.assignment_outlined, '1. Share Details', 'Tell us about your idea or scope.'),
      (Icons.forum_outlined, '2. Discussion', 'Engineers review goals & approach.'),
      (Icons.description_outlined, '3. Proposal', 'Tailored architecture, timeline & plan.'),
      (Icons.code_rounded, '4. Project Kickoff', 'Assemble the team and start building.'),
    ];
    const capabilities = [
      'Custom Software Solutions',
      'ERP & Enterprise Systems',
      'Web & Mobile Applications',
      'SaaS & Digital Products',
      'AI & Automation Solutions',
      'Product Modernization',
    ];

    return Column(
      key: _processKey,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: ShamiitPalette.borderLight),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text('What Happens ',
                      style: ShamiitPalette.serif(
                          fontSize: MediaQuery.sizeOf(context).width >= 600 ? 26 : 22,
                          color: ShamiitPalette.ink)),
                  GradientText('Next?',
                      gradient: ShamiitPalette.textDarkGradient,
                      style: ShamiitPalette.serif(
                          fontSize: MediaQuery.sizeOf(context).width >= 600 ? 26 : 22,
                          fontStyle: FontStyle.italic)),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                'A simple, transparent and collaborative process to get started.',
                style: ShamiitPalette.sans(
                    fontSize: 13.2, color: ShamiitPalette.inkMuted),
              ),
              const SizedBox(height: 18),
              LayoutBuilder(
                builder: (context, constraints) {
                  final cols = constraints.maxWidth >= 420 ? 2 : 1;
                  const gap = 12.0;
                  final cw = (constraints.maxWidth - gap * (cols - 1)) / cols;
                  return Wrap(
                    spacing: gap,
                    runSpacing: gap,
                    children: steps
                        .map((s) => SizedBox(
                              width: cw,
                              child: Container(
                                padding: const EdgeInsets.all(14),
                                decoration: BoxDecoration(
                                  color: ShamiitPalette.softBg,
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                      color: ShamiitPalette.borderLight),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Icon(s.$1,
                                        size: 22, color: ShamiitPalette.violet),
                                    const SizedBox(height: 8),
                                    Text(s.$2,
                                        style: ShamiitPalette.sans(
                                            fontSize: 13.5,
                                            fontWeight: FontWeight.w800,
                                            color: ShamiitPalette.ink)),
                                    const SizedBox(height: 4),
                                    Text(s.$3,
                                        style: ShamiitPalette.sans(
                                            fontSize: 12.2,
                                            color: ShamiitPalette.inkMuted)),
                                  ],
                                ),
                              ),
                            ))
                        .toList(),
                  );
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: const Color(0xFFF5F3FF),
            borderRadius: BorderRadius.circular(20),
            border:
                Border.all(color: ShamiitPalette.violet.withValues(alpha: 0.16)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('What Can We Build for You?',
                  style: ShamiitPalette.serif(
                      fontSize: 22, color: ShamiitPalette.ink)),
              const SizedBox(height: 14),
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: SizedBox(
                      width: 88,
                      height: 88,
                      child: Image.asset(
                        'assets/images/start_project_layers_3d.jpg',
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => const Icon(
                          Icons.layers_rounded,
                          size: 46,
                          color: ShamiitPalette.violet,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Wrap(
                      spacing: 12,
                      runSpacing: 10,
                      children: capabilities
                          .map((c) => SizedBox(
                                width: 205,
                                child: Row(
                                  children: [
                                    const Icon(Icons.check_rounded,
                                        size: 18, color: ShamiitPalette.violet),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(c,
                                          style: ShamiitPalette.sans(
                                              fontSize: 13.2,
                                              fontWeight: FontWeight.w700,
                                              color: ShamiitPalette.ink)),
                                    ),
                                  ],
                                ),
                              ))
                          .toList(),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  InputDecoration _dec(String label, String hint, IconData icon) {
    return InputDecoration(
      labelText: label,
      hintText: hint,
      prefixIcon: Icon(icon, size: 18, color: ShamiitPalette.violet),
      filled: true,
      fillColor: ShamiitPalette.softBg,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: ShamiitPalette.borderLight),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: ShamiitPalette.borderLight),
      ),
    );
  }
}
