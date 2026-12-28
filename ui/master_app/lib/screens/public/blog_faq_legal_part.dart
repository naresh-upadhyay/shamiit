part of 'products_about_screens.dart';

class BlogListScreen extends ConsumerStatefulWidget {
  const BlogListScreen({super.key});

  @override
  ConsumerState<BlogListScreen> createState() => _BlogListScreenState();
}

class _BlogListScreenState extends ConsumerState<BlogListScreen> {
  String _cat = 'All';
  String _search = '';

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(publicWebsiteProvider);
    final blogPage = data.page('blog');
    final w = MediaQuery.sizeOf(context).width;
    final isWide = w >= 1020;

    final categories = <String>{'All'};
    for (final b in data.blogs) {
      categories.add('${b['category'] ?? 'Engineering'}');
    }

    final filtered = data.blogs.where((b) {
      if (_cat != 'All' && '${b['category'] ?? ''}' != _cat) return false;
      if (_search.trim().isEmpty) return true;
      final q = _search.toLowerCase();
      return '${b['title'] ?? ''}'.toLowerCase().contains(q) ||
          '${b['excerpt'] ?? ''}'.toLowerCase().contains(q) ||
          '${b['category'] ?? ''}'.toLowerCase().contains(q);
    }).toList();

    return ShamiitPublicScaffold(
      activeNav: 'insights',
      pageKey: 'blog',
      bannerTitle: 'Exploring AI, ERP or ',
      bannerHighlight: 'Cloud Modernization?',
      bannerSub:
          'Collaborate directly with SHAMIIT architects on custom software, RAG agents, or institutional ERP deployments.',
      bannerButtonLabel: 'Start a Project',
      bannerButtonRoute: '/start-a-project',
      child: Column(
        children: [
          ShamiitInnerHero(
            breadcrumbs: const [('Home', '/'), ('Insights & Blogs', '/blog')],
            title: '${blogPage['hero_title'] ?? 'Engineering'}',
            highlight: '${blogPage['hero_highlight'] ?? 'Insights & Research'}',
            subtitle:
                '${blogPage['hero_subtitle'] ?? 'Technical papers, MSME architecture blueprints, AI ROI analyses, and product engineering stories from Shami Innovation and Technologies LLP.'}',
            primaryLabel: '${blogPage['primary_cta_label'] ?? 'Read Kisan Mitra MOAT'}',
            primaryRoute: '${blogPage['primary_cta_href'] ?? '/kisan-mitra-moat'}'.replaceAll(RegExp(r'/$'), ''),
            onPrimary: () => shamiitSmartNavigate(context, '${blogPage['primary_cta_href'] ?? '/kisan-mitra-moat'}'.replaceAll(RegExp(r'/$'), '')),
            secondaryLabel: '${blogPage['secondary_cta_label'] ?? 'All Products'}',
            secondaryRoute: '${blogPage['secondary_cta_href'] ?? '/products'}'.replaceAll(RegExp(r'/$'), ''),
            onSecondary: () => shamiitSmartNavigate(context, '${blogPage['secondary_cta_href'] ?? '/products'}'.replaceAll(RegExp(r'/$'), '')),
            heroImageAsset: 'assets/images/hero_solutions_3d.jpg',
            stripItems: const [
              (Icons.auto_awesome_rounded, 'AI & Agentic SDLC', 'Applied research on SME ROI & AgriTech.'),
              (Icons.school_outlined, 'EdTech & ERP Guides', 'Operational strategies for schools & institutes.'),
              (Icons.dns_outlined, 'Open-Source Backbones', 'Practical cloud stacks built under budget.'),
              (Icons.verified_user_outlined, 'Founder & Company Story', 'Inside Shami Innovation & Technologies LLP.'),
            ],
          ),
          Container(
            width: double.infinity,
            color: Colors.white,
            padding: EdgeInsets.symmetric(horizontal: isWide ? 40 : 18, vertical: 54),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1320),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 12,
                      runSpacing: 12,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        SizedBox(
                          width: isWide ? 320 : double.infinity,
                          child: TextField(
                            onChanged: (v) => setState(() => _search = v),
                            decoration: InputDecoration(
                              hintText: 'Search articles & research...',
                              prefixIcon: const Icon(Icons.search_rounded, size: 18),
                              filled: true,
                              fillColor: ShamiitPalette.softBg,
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                                borderSide: const BorderSide(
                                    color: ShamiitPalette.borderLight),
                              ),
                            ),
                          ),
                        ),
                        ...categories.map((c) {
                          final act = _cat == c;
                          return ChoiceChip(
                            label: Text(c),
                            selected: act,
                            selectedColor: ShamiitPalette.violet,
                            backgroundColor: ShamiitPalette.softBg,
                            labelStyle: ShamiitPalette.sans(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: act ? Colors.white : ShamiitPalette.ink),
                            onSelected: (_) => setState(() => _cat = c),
                          );
                        }),
                      ],
                    ),
                    const SizedBox(height: 28),
                    if (!data.loaded && data.blogs.isEmpty)
                      const Padding(
                        padding: EdgeInsets.all(40),
                        child: Center(child: CircularProgressIndicator()),
                      )
                    else
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final cols = constraints.maxWidth >= 1040
                              ? 3
                              : (constraints.maxWidth >= 640 ? 2 : 1);
                          const gap = 18.0;
                          final cw = (constraints.maxWidth - gap * (cols - 1)) / cols;
                          return Wrap(
                            spacing: gap,
                            runSpacing: gap,
                            children: filtered.map((b) {
                              final slug = '${b['slug'] ?? ''}';
                              final route = '/blog/$slug';
                              return SizedBox(
                                width: cw,
                                child: ShamiitRouteLink(
                                  route: route,
                                  onTapOverride: () => context.go(route),
                                  child: Container(
                                    padding: const EdgeInsets.all(22),
                                    decoration: BoxDecoration(
                                      color: ShamiitPalette.softBg,
                                      borderRadius: BorderRadius.circular(18),
                                      border: Border.all(
                                          color: ShamiitPalette.borderLight),
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          mainAxisAlignment:
                                              MainAxisAlignment.spaceBetween,
                                          children: [
                                            Container(
                                              padding: const EdgeInsets.symmetric(
                                                  horizontal: 10, vertical: 4),
                                              decoration: BoxDecoration(
                                                color: Colors.white,
                                                borderRadius:
                                                    BorderRadius.circular(99),
                                              ),
                                              child: Text(
                                                '${b['category'] ?? 'Insights'}',
                                                style: ShamiitPalette.sans(
                                                    fontSize: 11,
                                                    fontWeight: FontWeight.w700,
                                                    color: ShamiitPalette.violet),
                                              ),
                                            ),
                                            Text(
                                              '${b['read_time'] ?? '6 min read'}',
                                              style: ShamiitPalette.sans(
                                                  fontSize: 11.5,
                                                  color:
                                                      ShamiitPalette.inkMuted),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 14),
                                        Text(
                                          '${b['title'] ?? ''}',
                                          style: ShamiitPalette.sans(
                                              fontSize: 16.5,
                                              fontWeight: FontWeight.w800,
                                              color: ShamiitPalette.ink,
                                              height: 1.35),
                                        ),
                                        const SizedBox(height: 10),
                                        Text(
                                          '${b['excerpt'] ?? ''}',
                                          maxLines: 3,
                                          overflow: TextOverflow.ellipsis,
                                          style: ShamiitPalette.sans(
                                              fontSize: 13.2,
                                              color: ShamiitPalette.inkMuted,
                                              height: 1.55),
                                        ),
                                        const SizedBox(height: 16),
                                        Row(
                                          mainAxisAlignment:
                                              MainAxisAlignment.spaceBetween,
                                          children: [
                                            Text(
                                              'By ${b['author_name'] ?? 'SHAMIIT'}',
                                              style: ShamiitPalette.sans(
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.w600,
                                                  color:
                                                      ShamiitPalette.inkMuted),
                                            ),
                                            Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Text('Read Article',
                                                    style: ShamiitPalette.sans(
                                                        fontSize: 12.8,
                                                        fontWeight:
                                                            FontWeight.w700,
                                                        color: ShamiitPalette
                                                            .violet)),
                                                const SizedBox(width: 4),
                                                const Icon(
                                                    Icons.arrow_forward_rounded,
                                                    size: 14,
                                                    color:
                                                        ShamiitPalette.violet),
                                              ],
                                            ),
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
            ),
          ),
        ],
      ),
    );
  }
}

String _stripLegacyBlogTail(String md) {
  final re = RegExp(
    r'(?:\r?\n)*\s*(?:Partner With SHAMIIT|Leave a Reply\s*Cancel reply)[\s\S]*$',
    caseSensitive: false,
  );
  return md.replaceFirst(re, '').trim();
}

class BlogDetailScreen extends ConsumerWidget {
  final String slug;
  const BlogDetailScreen({super.key, required this.slug});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(publicWebsiteProvider);
    final w = MediaQuery.sizeOf(context).width;
    final isWide = w >= 980;
    final post = data.blogBySlug(slug);

    if (post != null && '${post['content_md'] ?? ''}'.trim().isEmpty) {
      Future.microtask(() => ref.read(publicWebsiteProvider.notifier).ensureFullLoaded());
    }

    if (!data.loaded && post == null) {
      return const ShamiitPublicScaffold(
        activeNav: 'insights',
        child: Padding(
          padding: EdgeInsets.all(80),
          child: Center(child: CircularProgressIndicator()),
        ),
      );
    }

    if (post == null) {
      return const BlogListScreen();
    }

    final tags = (post['tags'] as List<dynamic>? ?? []).map((e) => '$e').toList();
    final contentMd = _stripLegacyBlogTail('${post['content_md'] ?? post['excerpt'] ?? ''}');
    final mdSections = _splitMarkdownH2Sections(contentMd);
    final allowComments = post['allow_comments'] != false;
    final commentCount = (post['comment_count'] as num?)?.toInt() ?? 0;
    final related = data.blogs
        .where((b) => '${b['slug'] ?? ''}' != '${post['slug'] ?? ''}')
        .take(3)
        .toList();

    return ShamiitPublicScaffold(
      activeNav: 'insights',
      pageKey: 'blog',
      child: Column(
        children: [
          ShamiitInnerHero(
            breadcrumbs: [
              ('Home', '/'),
              ('Insights & Blogs', '/blog'),
              ('${post['category'] ?? 'Article'}', '/blog'),
            ],
            title: '${post['title'] ?? 'SHAMIIT Article'}',
            highlight: '',
            subtitle: '${post['excerpt'] ?? ''}',
            primaryLabel: 'Start a Project',
            primaryRoute: '/start-a-project',
            onPrimary: () => shamiitSmartNavigate(context, '/start-a-project'),
            secondaryLabel: 'All Articles',
            secondaryRoute: '/blog',
            onSecondary: () => shamiitSmartNavigate(context, '/blog'),
            heroImageAsset: 'assets/images/hero_solutions_3d.jpg',
            stripItems: [
              (Icons.person_outline_rounded, '${post['author_name'] ?? 'SHAMIIT Engineering'}', 'Author'),
              (Icons.calendar_today_outlined, '${post['published_label'] ?? '2026'}', 'Published'),
              (Icons.schedule_rounded, '${post['read_time'] ?? '6 min read'}', 'Reading Time'),
              (Icons.forum_outlined, '$commentCount Comments', '${post['category'] ?? 'Engineering'}'),
            ],
          ),
          Container(
            width: double.infinity,
            color: Colors.white,
            padding: EdgeInsets.symmetric(horizontal: isWide ? 40 : 18, vertical: 54),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1220),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    LayoutBuilder(
                      builder: (context, bc) {
                        final twoCol = bc.maxWidth >= 980;
                        final sidebar = Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Container(
                              padding: const EdgeInsets.all(20),
                              decoration: BoxDecoration(
                                color: ShamiitPalette.softBg,
                                borderRadius: BorderRadius.circular(18),
                                border: Border.all(color: ShamiitPalette.borderLight),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'PUBLISHED BY',
                                    style: ShamiitPalette.sans(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: 1.3,
                                      color: ShamiitPalette.violet,
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    '${post['author_name'] ?? 'SHAMIIT Engineering Desk'}',
                                    style: ShamiitPalette.sans(
                                      fontSize: 15.5,
                                      fontWeight: FontWeight.w800,
                                      color: ShamiitPalette.ink,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    'Shami Innovation and Technologies LLP (LLPIN: ABZ-3395)',
                                    style: ShamiitPalette.sans(
                                      fontSize: 12.2,
                                      color: ShamiitPalette.inkMuted,
                                      height: 1.45,
                                    ),
                                  ),
                                  if (tags.isNotEmpty) ...[
                                    const Divider(height: 22),
                                    Wrap(
                                      spacing: 6,
                                      runSpacing: 6,
                                      children: tags
                                          .map((t) => Container(
                                                padding: const EdgeInsets.symmetric(
                                                    horizontal: 10, vertical: 4),
                                                decoration: BoxDecoration(
                                                  color: Colors.white,
                                                  borderRadius: BorderRadius.circular(99),
                                                  border: Border.all(
                                                      color: ShamiitPalette.borderLight),
                                                ),
                                                child: Text(
                                                  t,
                                                  style: ShamiitPalette.sans(
                                                      fontSize: 11.2,
                                                      fontWeight: FontWeight.w700,
                                                      color: ShamiitPalette.ink),
                                                ),
                                              ))
                                          .toList(),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            if (mdSections.length > 1) ...[
                              const SizedBox(height: 16),
                              Container(
                                padding: const EdgeInsets.all(20),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(18),
                                  border: Border.all(color: ShamiitPalette.borderLight),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'IN THIS ARTICLE',
                                      style: ShamiitPalette.sans(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: 1.3,
                                        color: ShamiitPalette.inkMuted,
                                      ),
                                    ),
                                    const SizedBox(height: 12),
                                    ...mdSections.asMap().entries.where((e) => e.value.heading.isNotEmpty).map(
                                          (e) => Padding(
                                            padding: const EdgeInsets.only(bottom: 8),
                                            child: InkWell(
                                              onTap: () {
                                                final ctx = e.value.anchorKey.currentContext;
                                                if (ctx != null) {
                                                  Scrollable.ensureVisible(
                                                    ctx,
                                                    duration: const Duration(milliseconds: 380),
                                                    alignment: 0.08,
                                                  );
                                                }
                                              },
                                              child: Row(
                                                crossAxisAlignment: CrossAxisAlignment.start,
                                                children: [
                                                  Text(
                                                    '${(e.key + 1).toString().padLeft(2, '0')}.',
                                                    style: ShamiitPalette.sans(
                                                        fontSize: 12,
                                                        fontWeight: FontWeight.w800,
                                                        color: ShamiitPalette.violet),
                                                  ),
                                                  const SizedBox(width: 8),
                                                  Expanded(
                                                    child: Text(
                                                      e.value.heading,
                                                      style: ShamiitPalette.sans(
                                                        fontSize: 12.6,
                                                        fontWeight: FontWeight.w600,
                                                        color: ShamiitPalette.ink,
                                                        height: 1.4,
                                                      ),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                        ),
                                  ],
                                ),
                              ),
                            ],
                          ],
                        );

                        final articleCol = mdSections.length > 1
                            ? Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: mdSections.asMap().entries.map((entry) {
                                  final sec = entry.value;
                                  return Container(
                                    key: sec.anchorKey,
                                    margin: const EdgeInsets.only(bottom: 18),
                                    padding: EdgeInsets.all(isWide ? 28 : 20),
                                    decoration: BoxDecoration(
                                      color: Colors.white,
                                      borderRadius: BorderRadius.circular(20),
                                      border: Border.all(color: ShamiitPalette.borderLight),
                                      boxShadow: [
                                        BoxShadow(
                                          color: ShamiitPalette.navy.withValues(alpha: 0.03),
                                          blurRadius: 18,
                                          offset: const Offset(0, 6),
                                        ),
                                      ],
                                    ),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        if (sec.heading.isNotEmpty) ...[
                                          Text(
                                            sec.heading,
                                            style: ShamiitPalette.serif(
                                              fontSize: isWide ? 24 : 20,
                                              color: ShamiitPalette.ink,
                                            ),
                                          ),
                                          const SizedBox(height: 14),
                                        ],
                                        if (sec.body.trim().isNotEmpty)
                                          MarkdownBody(
                                            data: sec.body,
                                            selectable: false,
                                            styleSheet: _editorialMarkdownStyle(),
                                          ),
                                      ],
                                    ),
                                  );
                                }).toList(),
                              )
                            : Container(
                                width: double.infinity,
                                padding: EdgeInsets.all(isWide ? 34 : 20),
                                decoration: BoxDecoration(
                                  color: ShamiitPalette.softBg,
                                  borderRadius: BorderRadius.circular(22),
                                  border: Border.all(color: ShamiitPalette.borderLight),
                                ),
                                child: MarkdownBody(
                                  data: contentMd,
                                  selectable: false,
                                  styleSheet: _editorialMarkdownStyle(),
                                ),
                              );

                        if (twoCol) {
                          return Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              SizedBox(width: 290, child: sidebar),
                              const SizedBox(width: 28),
                              Expanded(child: articleCol),
                            ],
                          );
                        }
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            articleCol,
                            const SizedBox(height: 16),
                            sidebar,
                          ],
                        );
                      },
                    ),
                    const SizedBox(height: 28),
                    if (allowComments) ...[
                      _BlogCommentsSection(
                        slug: '${post['slug'] ?? slug}',
                        articleTitle: '${post['title'] ?? ''}',
                      ),
                      const SizedBox(height: 32),
                    ],
                    if (related.isNotEmpty) ...[
                      Text(
                        'Continue Reading',
                        style: ShamiitPalette.serif(
                            fontSize: isWide ? 28 : 22, color: ShamiitPalette.ink),
                      ),
                      const SizedBox(height: 14),
                      Wrap(
                        spacing: 16,
                        runSpacing: 16,
                        children: related.map((b) {
                          final rRoute = '/blog/${b['slug'] ?? ''}';
                          return SizedBox(
                            width: isWide ? 380 : double.infinity,
                            child: ShamiitRouteLink(
                              route: rRoute,
                              onTapOverride: () => context.go(rRoute),
                              child: Container(
                                padding: const EdgeInsets.all(18),
                                decoration: BoxDecoration(
                                  color: ShamiitPalette.softBg,
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(color: ShamiitPalette.borderLight),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text('${b['category'] ?? 'Insights'}',
                                        style: ShamiitPalette.sans(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w700,
                                            color: ShamiitPalette.violet)),
                                    const SizedBox(height: 6),
                                    Text('${b['title'] ?? ''}',
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: ShamiitPalette.sans(
                                            fontSize: 14.5,
                                            fontWeight: FontWeight.w800,
                                            color: ShamiitPalette.ink)),
                                    const SizedBox(height: 6),
                                    Text('Read Article ->',
                                        style: ShamiitPalette.sans(
                                            fontSize: 12.2,
                                            fontWeight: FontWeight.w700,
                                            color: ShamiitPalette.violet)),
                                  ],
                                ),
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 24),
                    ],
                    ShamiitRouteLink(
                      route: '/blog',
                      onTapOverride: () => context.go('/blog'),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 18, vertical: 11),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(11),
                          border: Border.all(color: ShamiitPalette.borderLight),
                        ),
                        child: const Text('<- Back to All Insights & Blogs'),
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
}

class _BlogCommentsSection extends ConsumerStatefulWidget {
  final String slug;
  final String articleTitle;

  const _BlogCommentsSection({
    required this.slug,
    required this.articleTitle,
  });

  @override
  ConsumerState<_BlogCommentsSection> createState() =>
      _BlogCommentsSectionState();
}

class _BlogCommentsSectionState extends ConsumerState<_BlogCommentsSection> {
  static const _kNameKey = 'shamiit_blog_comment_name';
  static const _kEmailKey = 'shamiit_blog_comment_email';
  static const _kWebKey = 'shamiit_blog_comment_website';
  static const _kSaveKey = 'shamiit_blog_comment_save';

  final _formKey = GlobalKey<FormState>();
  final _commentCtrl = TextEditingController();
  final _nameCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _websiteCtrl = TextEditingController();
  final _formScrollKey = GlobalKey();

  bool _loading = true;
  bool _submitting = false;
  bool _saveDetails = true;
  String _sort = 'newest';
  int _total = 0;
  List<Map<String, dynamic>> _comments = [];
  Map<String, dynamic>? _replyingTo;
  String? _statusMsg;
  bool _statusIsError = false;
  final Set<String> _likedIds = {};

  @override
  void initState() {
    super.initState();
    _loadSavedIdentity();
    _loadComments();
  }

  @override
  void didUpdateWidget(covariant _BlogCommentsSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.slug != widget.slug) {
      _replyingTo = null;
      _statusMsg = null;
      _loadComments();
    }
  }

  @override
  void dispose() {
    _commentCtrl.dispose();
    _nameCtrl.dispose();
    _emailCtrl.dispose();
    _websiteCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadSavedIdentity() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final shouldSave = prefs.getBool(_kSaveKey) ?? true;
      if (!mounted) return;
      setState(() {
        _saveDetails = shouldSave;
        if (shouldSave) {
          _nameCtrl.text = prefs.getString(_kNameKey) ?? '';
          _emailCtrl.text = prefs.getString(_kEmailKey) ?? '';
          _websiteCtrl.text = prefs.getString(_kWebKey) ?? '';
        }
      });
    } catch (_) {}
  }

  Future<void> _persistIdentity() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_kSaveKey, _saveDetails);
      if (_saveDetails) {
        await prefs.setString(_kNameKey, _nameCtrl.text.trim());
        await prefs.setString(_kEmailKey, _emailCtrl.text.trim());
        await prefs.setString(_kWebKey, _websiteCtrl.text.trim());
      } else {
        await prefs.remove(_kNameKey);
        await prefs.remove(_kEmailKey);
        await prefs.remove(_kWebKey);
      }
    } catch (_) {}
  }

  Future<void> _loadComments() async {
    setState(() => _loading = true);
    try {
      final encoded = Uri.encodeComponent(widget.slug);
      final res = await MasterApiService()
          .get('/api/public/website/blogs/$encoded/comments?sort=$_sort');
      final data = Map<String, dynamic>.from(res['data'] as Map? ?? {});
      final list = (data['comments'] as List<dynamic>? ?? [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      if (!mounted) return;
      setState(() {
        _comments = list;
        _total = (data['total'] as num?)?.toInt() ?? list.length;
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _submitComment() async {
    if (_submitting) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;

    setState(() {
      _submitting = true;
      _statusMsg = null;
      _statusIsError = false;
    });

    try {
      await _persistIdentity();
      final encoded = Uri.encodeComponent(widget.slug);
      final res = await MasterApiService().post(
        '/api/public/website/blogs/$encoded/comments',
        {
          'author_name': _nameCtrl.text.trim(),
          'author_email': _emailCtrl.text.trim(),
          if (_websiteCtrl.text.trim().isNotEmpty)
            'author_website': _websiteCtrl.text.trim(),
          'comment_body': _commentCtrl.text.trim(),
          if (_replyingTo != null) 'parent_id': '${_replyingTo!['id']}',
        },
      );
      final d = Map<String, dynamic>.from(res['data'] as Map? ?? {});
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _commentCtrl.clear();
        _replyingTo = null;
        _statusIsError = false;
        _statusMsg =
            '${d['message'] ?? 'Your comment has been posted successfully.'}';
      });
      await _loadComments();
      ref.read(publicWebsiteProvider.notifier).refresh();
    } on MasterApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _statusIsError = true;
        _statusMsg = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _statusIsError = true;
        _statusMsg = 'Could not submit your comment. Please try again.';
      });
    }
  }

  Future<void> _markHelpful(String commentId) async {
    if (_likedIds.contains(commentId)) return;
    setState(() => _likedIds.add(commentId));
    try {
      await MasterApiService()
          .post('/api/public/website/blogs/comments/$commentId/helpful', {});
      await _loadComments();
    } catch (_) {
      if (mounted) setState(() => _likedIds.remove(commentId));
    }
  }

  void _startReply(Map<String, dynamic> target) {
    setState(() {
      _replyingTo = target;
      _statusMsg = null;
    });
    final ctx = _formScrollKey.currentContext;
    if (ctx != null) {
      Scrollable.ensureVisible(
        ctx,
        duration: const Duration(milliseconds: 350),
        alignment: 0.15,
      );
    }
  }

  String _formatDate(dynamic raw) {
    final dt = DateTime.tryParse('${raw ?? ''}')?.toLocal();
    if (dt == null) return 'Recently';
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
    ];
    final h = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
    final m = dt.minute.toString().padLeft(2, '0');
    final ap = dt.hour >= 12 ? 'PM' : 'AM';
    return '${months[dt.month - 1]} ${dt.day}, ${dt.year} · $h:$m $ap';
  }

  Widget _commentCard(Map<String, dynamic> c, {int depth = 0}) {
    final id = '${c['id'] ?? ''}';
    final name = '${c['author_name'] ?? 'Reader'}';
    final role = '${c['author_role'] ?? 'Reader'}';
    final isStaff = c['is_staff_reply'] == true;
    final isPinned = c['is_pinned'] == true;
    final body = '${c['comment_body'] ?? ''}';
    final website = '${c['author_website'] ?? ''}'.trim();
    final likes = (c['likes_count'] as num?)?.toInt() ?? 0;
    final replies = (c['replies'] as List<dynamic>? ?? [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    final initials = name
        .split(RegExp(r'\s+'))
        .where((s) => s.isNotEmpty)
        .take(2)
        .map((s) => s[0].toUpperCase())
        .join();
    final liked = _likedIds.contains(id);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          margin: EdgeInsets.only(left: depth > 0 ? (depth.clamp(1, 3) * 24.0) : 0, bottom: 12),
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: isStaff
                ? ShamiitPalette.violet.withValues(alpha: 0.05)
                : (depth > 0 ? ShamiitPalette.softBg : Colors.white),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: isStaff
                  ? ShamiitPalette.violet.withValues(alpha: 0.35)
                  : ShamiitPalette.borderLight,
              width: isStaff ? 1.4 : 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      gradient: isStaff ? ShamiitPalette.ctaGradient : null,
                      color: isStaff ? null : ShamiitPalette.navy.withValues(alpha: 0.08),
                      shape: BoxShape.circle,
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      initials.isEmpty ? 'R' : initials,
                      style: ShamiitPalette.sans(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: isStaff ? Colors.white : ShamiitPalette.ink,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          name,
                          style: ShamiitPalette.sans(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w800,
                            color: ShamiitPalette.ink,
                          ),
                        ),
                        if (isStaff)
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 9, vertical: 3),
                            decoration: BoxDecoration(
                              gradient: ShamiitPalette.ctaGradient,
                              borderRadius: BorderRadius.circular(99),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.verified_rounded,
                                    size: 12, color: Colors.white),
                                const SizedBox(width: 4),
                                Text(
                                  role.isNotEmpty ? role : 'SHAMIIT Official',
                                  style: ShamiitPalette.sans(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                    color: Colors.white,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        if (isPinned)
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(
                              color: Colors.amber.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(99),
                            ),
                            child: Text(
                              'Pinned',
                              style: ShamiitPalette.sans(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                color: Colors.amber.shade900,
                              ),
                            ),
                          ),
                        Text(
                          _formatDate(c['created_at']),
                          style: ShamiitPalette.sans(
                            fontSize: 12,
                            color: ShamiitPalette.inkMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                body,
                style: ShamiitPalette.sans(
                  fontSize: 14.2,
                  color: ShamiitPalette.ink,
                  height: 1.6,
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 14,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  InkWell(
                    onTap: () => _markHelpful(id),
                    borderRadius: BorderRadius.circular(8),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 4),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            liked
                                ? Icons.thumb_up_alt_rounded
                                : Icons.thumb_up_alt_outlined,
                            size: 14,
                            color: liked
                                ? ShamiitPalette.violet
                                : ShamiitPalette.inkMuted,
                          ),
                          const SizedBox(width: 5),
                          Text(
                            'Helpful ($likes)',
                            style: ShamiitPalette.sans(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: liked
                                  ? ShamiitPalette.violet
                                  : ShamiitPalette.inkMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  InkWell(
                    onTap: () => _startReply(c),
                    borderRadius: BorderRadius.circular(8),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 4),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.reply_rounded,
                              size: 15, color: ShamiitPalette.violet),
                          const SizedBox(width: 5),
                          Text(
                            'Reply',
                            style: ShamiitPalette.sans(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: ShamiitPalette.violet,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (website.isNotEmpty)
                    InkWell(
                      onTap: () {
                        final uri = Uri.tryParse(website);
                        if (uri != null) {
                          launchUrl(uri, mode: LaunchMode.externalApplication);
                        }
                      },
                      child: Text(
                        Uri.tryParse(website)?.host ?? website,
                        style: ShamiitPalette.sans(
                          fontSize: 11.8,
                          color: ShamiitPalette.inkMuted,
                          decoration: TextDecoration.underline,
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
        ...replies.map((r) => _commentCard(r, depth: depth + 1)),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    final isWide = w >= 800;

    return Container(
      padding: EdgeInsets.all(isWide ? 30 : 20),
      decoration: BoxDecoration(
        color: ShamiitPalette.softBg,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: ShamiitPalette.borderLight),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 14,
            runSpacing: 12,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'COMMUNITY & EDITORIAL DISCUSSION',
                    style: ShamiitPalette.sans(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.3,
                      color: ShamiitPalette.violet,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Comments & Replies ($_total)',
                    style: ShamiitPalette.serif(
                      fontSize: isWide ? 28 : 22,
                      color: ShamiitPalette.ink,
                    ),
                  ),
                ],
              ),
              Wrap(
                spacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  for (final opt in [
                    ('newest', 'Newest'),
                    ('top', 'Most Helpful'),
                    ('oldest', 'Oldest'),
                  ])
                    ChoiceChip(
                      label: Text(opt.$2),
                      selected: _sort == opt.$1,
                      selectedColor: ShamiitPalette.violet,
                      backgroundColor: Colors.white,
                      labelStyle: ShamiitPalette.sans(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: _sort == opt.$1
                            ? Colors.white
                            : ShamiitPalette.ink,
                      ),
                      onSelected: (_) {
                        setState(() => _sort = opt.$1);
                        _loadComments();
                      },
                    ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 20),

          // Live Discussion List
          if (_loading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 28),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_comments.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(22),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: ShamiitPalette.borderLight),
              ),
              child: Row(
                children: [
                  const Icon(Icons.forum_outlined,
                      size: 22, color: ShamiitPalette.violet),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'No comments yet. Be the first reader to share a question or perspective on this article.',
                      style: ShamiitPalette.sans(
                        fontSize: 13.5,
                        color: ShamiitPalette.inkMuted,
                      ),
                    ),
                  ),
                ],
              ),
            )
          else
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: _comments.map((c) => _commentCard(c)).toList(),
            ),

          const SizedBox(height: 24),

          // Real Working Leave a Reply / Comment Composer
          Container(
            key: _formScrollKey,
            padding: EdgeInsets.all(isWide ? 24 : 18),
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
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          _replyingTo == null
                              ? 'Leave a Comment'
                              : 'Reply to ${_replyingTo!['author_name'] ?? 'Comment'}',
                          style: ShamiitPalette.serif(
                            fontSize: 22,
                            color: ShamiitPalette.ink,
                          ),
                        ),
                      ),
                      if (_replyingTo != null)
                        TextButton.icon(
                          onPressed: () => setState(() => _replyingTo = null),
                          icon: const Icon(Icons.close_rounded, size: 16),
                          label: const Text('Cancel Reply'),
                        ),
                    ],
                  ),
                  if (_replyingTo != null) ...[
                    const SizedBox(height: 8),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: ShamiitPalette.violet.withValues(alpha: 0.06),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                            color: ShamiitPalette.violet.withValues(alpha: 0.25)),
                      ),
                      child: Text(
                        '"${'${_replyingTo!['comment_body'] ?? ''}'.length > 140 ? '${'${_replyingTo!['comment_body']}'.substring(0, 140)}...' : '${_replyingTo!['comment_body'] ?? ''}'}',
                        style: ShamiitPalette.sans(
                          fontSize: 12.5,
                          color: ShamiitPalette.inkMuted,
                        ).copyWith(fontStyle: FontStyle.italic),
                      ),
                    ),
                  ],
                  const SizedBox(height: 6),
                  Text(
                    'Your email address will not be published. Required fields are marked *',
                    style: ShamiitPalette.sans(
                      fontSize: 12.5,
                      color: ShamiitPalette.inkMuted,
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: _commentCtrl,
                    maxLines: 4,
                    decoration: _dec(
                      'Comment *',
                      _replyingTo == null
                          ? 'Share your thoughts, technical question, or implementation experience...'
                          : 'Write your reply...',
                    ),
                    validator: (v) => (v == null || v.trim().length < 2)
                        ? 'Please enter at least 2 characters.'
                        : null,
                  ),
                  const SizedBox(height: 14),
                  LayoutBuilder(
                    builder: (context, bc) {
                      final cols = bc.maxWidth >= 680 ? 3 : 1;
                      if (cols == 3) {
                        return Row(
                          children: [
                            Expanded(child: _nameField()),
                            const SizedBox(width: 12),
                            Expanded(child: _emailField()),
                            const SizedBox(width: 12),
                            Expanded(child: _websiteField()),
                          ],
                        );
                      }
                      return Column(
                        children: [
                          _nameField(),
                          const SizedBox(height: 12),
                          _emailField(),
                          const SizedBox(height: 12),
                          _websiteField(),
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: 12),
                  InkWell(
                    onTap: () => setState(() => _saveDetails = !_saveDetails),
                    borderRadius: BorderRadius.circular(8),
                    child: Row(
                      children: [
                        Checkbox(
                          value: _saveDetails,
                          activeColor: ShamiitPalette.violet,
                          onChanged: (v) =>
                              setState(() => _saveDetails = v ?? false),
                        ),
                        Expanded(
                          child: Text(
                            'Save my name, email, and website in this browser for the next time I comment.',
                            style: ShamiitPalette.sans(
                              fontSize: 12.8,
                              color: ShamiitPalette.inkMuted,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (_statusMsg != null) ...[
                    const SizedBox(height: 12),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: (_statusIsError
                                ? Colors.red
                                : const Color(0xFF10B981))
                            .withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: (_statusIsError
                                  ? Colors.red
                                  : const Color(0xFF10B981))
                              .withValues(alpha: 0.35),
                        ),
                      ),
                      child: Text(
                        _statusMsg!,
                        style: ShamiitPalette.sans(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: _statusIsError
                              ? Colors.red.shade800
                              : const Color(0xFF065F46),
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  ShamiitGradientButton(
                    label: _submitting
                        ? 'Submitting...'
                        : (_replyingTo == null ? 'Post Comment' : 'Post Reply'),
                    icon: _replyingTo == null
                        ? Icons.send_rounded
                        : Icons.reply_rounded,
                    onPressed: _submitting ? () {} : _submitComment,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _nameField() => TextFormField(
        controller: _nameCtrl,
        decoration: _dec('Name *', 'Your full name'),
        validator: (v) => (v == null || v.trim().length < 2)
            ? 'Please enter your name.'
            : null,
      );

  Widget _emailField() => TextFormField(
        controller: _emailCtrl,
        keyboardType: TextInputType.emailAddress,
        decoration: _dec('Email *', 'you@company.com'),
        validator: (v) {
          final val = (v ?? '').trim();
          if (val.isEmpty || !val.contains('@') || !val.contains('.')) {
            return 'Enter a valid email address.';
          }
          return null;
        },
      );

  Widget _websiteField() => TextFormField(
        controller: _websiteCtrl,
        keyboardType: TextInputType.url,
        decoration: _dec('Website', 'https://yoursite.com (optional)'),
      );

  InputDecoration _dec(String label, String hint) => InputDecoration(
        labelText: label,
        hintText: hint,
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

class FaqPageScreen extends ConsumerStatefulWidget {
  const FaqPageScreen({super.key});

  @override
  ConsumerState<FaqPageScreen> createState() => _FaqPageScreenState();
}

class _FaqPageScreenState extends ConsumerState<FaqPageScreen> {
  String _selectedCat = 'All';
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(publicWebsiteProvider);
    final page = data.page('faq');
    final w = MediaQuery.sizeOf(context).width;
    final isWide = w >= 980;

    final categories = <String>{'All'};
    for (final f in data.faqs) {
      final c = '${f['category'] ?? ''}'.trim();
      if (c.isNotEmpty) {
        categories.add('${c[0].toUpperCase()}${c.substring(1)}');
      }
    }

    final filtered = data.faqs.where((f) {
      final cat = '${f['category'] ?? 'general'}'.trim().toLowerCase();
      if (_selectedCat != 'All' && cat != _selectedCat.toLowerCase()) {
        return false;
      }
      if (_query.trim().isEmpty) return true;
      final q = _query.toLowerCase();
      return '${f['question'] ?? ''}'.toLowerCase().contains(q) ||
          '${f['answer'] ?? ''}'.toLowerCase().contains(q);
    }).toList();

    return ShamiitPublicScaffold(
      activeNav: 'faq',
      pageKey: 'faq',
      child: Column(
        children: [
          ShamiitInnerHero(
            breadcrumbs: const [('Home', '/'), ('FAQ', '/faq')],
            title: '${page['hero_title'] ?? 'Frequently Asked'}',
            highlight: '${page['hero_highlight'] ?? 'Questions'}',
            subtitle:
                '${page['hero_subtitle'] ?? 'Answers on custom software source-code ownership, EduSHAMIIT ERP vs Apna School, 30-day trials, lifetime software licenses, AI solutions, and billing.'}',
            primaryLabel: '${page['primary_cta_label'] ?? 'Start a Project'}',
            primaryRoute: '${page['primary_cta_href'] ?? '/start-a-project'}'.replaceAll(RegExp(r'/$'), ''),
            onPrimary: () => shamiitSmartNavigate(context, '${page['primary_cta_href'] ?? '/start-a-project'}'.replaceAll(RegExp(r'/$'), '')),
            secondaryLabel: '${page['secondary_cta_label'] ?? 'Software Store'}',
            secondaryRoute: '${page['secondary_cta_href'] ?? '/shop'}'.replaceAll(RegExp(r'/$'), ''),
            onSecondary: () => shamiitSmartNavigate(context, '${page['secondary_cta_href'] ?? '/shop'}'.replaceAll(RegExp(r'/$'), '')),
            stripItems: const [
              (Icons.verified_user_outlined, 'LLPIN: ABZ-3395', 'Shami Innovation and Technologies LLP'),
              (Icons.code_rounded, 'Full IP Ownership', 'Clean code & transparent pricing.'),
              (Icons.vpn_key_outlined, 'Lifetime Licenses', 'One-time keys for SMEs & Schools.'),
              (Icons.support_agent_rounded, 'Direct Engineering Desk', '+91 95484 50539'),
            ],
          ),
          Container(
            width: double.infinity,
            color: Colors.white,
            padding: EdgeInsets.symmetric(horizontal: isWide ? 40 : 18, vertical: 54),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1020),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      data.sectionText('faq', 'faq_list_title',
                          'Answers Across Products, Engineering & Licensing'),
                      style: ShamiitPalette.serif(
                          fontSize: isWide ? 32 : 24, color: ShamiitPalette.ink),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      data.sectionText('faq', 'faq_list_subtitle',
                          'Filter by category or search across every documented question.'),
                      style: ShamiitPalette.sans(
                          fontSize: 14, color: ShamiitPalette.inkMuted),
                    ),
                    const SizedBox(height: 20),
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        SizedBox(
                          width: isWide ? 300 : double.infinity,
                          child: TextField(
                            onChanged: (v) => setState(() => _query = v),
                            decoration: InputDecoration(
                              hintText: 'Search questions & answers...',
                              prefixIcon: const Icon(Icons.search_rounded, size: 18),
                              filled: true,
                              fillColor: ShamiitPalette.softBg,
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                                borderSide: const BorderSide(
                                    color: ShamiitPalette.borderLight),
                              ),
                            ),
                          ),
                        ),
                        ...categories.map((c) {
                          final act = _selectedCat == c;
                          return ChoiceChip(
                            label: Text(c),
                            selected: act,
                            selectedColor: ShamiitPalette.violet,
                            backgroundColor: ShamiitPalette.softBg,
                            labelStyle: ShamiitPalette.sans(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: act ? Colors.white : ShamiitPalette.ink),
                            onSelected: (_) => setState(() => _selectedCat = c),
                          );
                        }),
                      ],
                    ),
                    const SizedBox(height: 24),
                    if (filtered.isEmpty)
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(28),
                        decoration: BoxDecoration(
                          color: ShamiitPalette.softBg,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: ShamiitPalette.borderLight),
                        ),
                        child: Text(
                          'No matching questions found. Try clearing your filter or contact us at info@shamiit.com.',
                          style: ShamiitPalette.sans(
                              fontSize: 14, color: ShamiitPalette.inkMuted),
                        ),
                      )
                    else
                      ...filtered.map((f) {
                        final cat = '${f['category'] ?? 'general'}'.toUpperCase();
                        return Container(
                          margin: const EdgeInsets.only(bottom: 14),
                          decoration: BoxDecoration(
                            color: ShamiitPalette.softBg,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: ShamiitPalette.borderLight),
                          ),
                          child: ExpansionTile(
                            shape: const Border(),
                            collapsedShape: const Border(),
                            tilePadding: const EdgeInsets.symmetric(
                                horizontal: 20, vertical: 6),
                            title: Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 8, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(99),
                                    border: Border.all(
                                        color: ShamiitPalette.violet
                                            .withValues(alpha: 0.25)),
                                  ),
                                  child: Text(
                                    cat,
                                    style: ShamiitPalette.sans(
                                        fontSize: 10,
                                        fontWeight: FontWeight.w800,
                                        color: ShamiitPalette.violet),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    '${f['question'] ?? ''}',
                                    style: ShamiitPalette.sans(
                                        fontSize: 15.5,
                                        fontWeight: FontWeight.w700,
                                        color: ShamiitPalette.ink),
                                  ),
                                ),
                              ],
                            ),
                            childrenPadding:
                                const EdgeInsets.fromLTRB(20, 0, 20, 18),
                            children: [
                              Align(
                                alignment: Alignment.centerLeft,
                                child: Text(
                                  '${f['answer'] ?? ''}',
                                  style: ShamiitPalette.sans(
                                      fontSize: 14.2,
                                      color: ShamiitPalette.inkMuted,
                                      height: 1.65),
                                ),
                              ),
                            ],
                          ),
                        );
                      }),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MarkdownSectionChunk {
  final String heading;
  final String body;
  final GlobalKey anchorKey;

  _MarkdownSectionChunk({
    required this.heading,
    required this.body,
    required this.anchorKey,
  });
}

List<_MarkdownSectionChunk> _splitMarkdownH2Sections(String md) {
  final lines = md.replaceAll('\r\n', '\n').split('\n');
  final chunks = <_MarkdownSectionChunk>[];
  String curHeading = '';
  final buf = <String>[];

  void flush() {
    final text = buf.join('\n').trim();
    if (curHeading.isNotEmpty || text.isNotEmpty) {
      chunks.add(_MarkdownSectionChunk(
        heading: curHeading,
        body: text,
        anchorKey: GlobalKey(),
      ));
    }
    buf.clear();
  }

  for (final line in lines) {
    final trimmed = line.trim();
    if (trimmed.startsWith('## ') && !trimmed.startsWith('###')) {
      flush();
      curHeading = trimmed.substring(3).trim();
    } else {
      buf.add(line);
    }
  }
  flush();
  return chunks;
}

MarkdownStyleSheet _editorialMarkdownStyle() {
  return MarkdownStyleSheet(
    h1: ShamiitPalette.serif(fontSize: 28, color: ShamiitPalette.ink, height: 1.25),
    h2: ShamiitPalette.serif(fontSize: 23, color: ShamiitPalette.ink, height: 1.3),
    h3: ShamiitPalette.sans(
        fontSize: 17, fontWeight: FontWeight.w800, color: ShamiitPalette.ink, height: 1.4),
    p: ShamiitPalette.sans(
        fontSize: 14.8, color: ShamiitPalette.ink, height: 1.74),
    strong: ShamiitPalette.sans(
        fontSize: 14.8, fontWeight: FontWeight.w800, color: ShamiitPalette.ink),
    em: ShamiitPalette.sans(
      fontSize: 14.8,
      color: ShamiitPalette.inkMuted,
    ).copyWith(fontStyle: FontStyle.italic),
    listBullet: ShamiitPalette.sans(
        fontSize: 15, color: ShamiitPalette.violet, fontWeight: FontWeight.w800),
    listIndent: 20,
    blockSpacing: 12,
    code: const TextStyle(
      fontFamily: 'monospace',
      fontSize: 13.2,
      color: Color(0xFF4C1D95),
      backgroundColor: Color(0xFFF3F0FF),
    ),
    blockquote: ShamiitPalette.sans(
        fontSize: 14.5, color: ShamiitPalette.ink, height: 1.65),
    blockquoteDecoration: BoxDecoration(
      color: const Color(0xFFF5F3FF),
      borderRadius: BorderRadius.circular(12),
      border: const Border(
        left: BorderSide(color: ShamiitPalette.violet, width: 4),
      ),
    ),
    blockquotePadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
    horizontalRuleDecoration: const BoxDecoration(
      border: Border(
        top: BorderSide(color: ShamiitPalette.borderLight, width: 1),
      ),
    ),
  );
}

class PublicInfoPageScreen extends ConsumerWidget {
  final String pageKey;

  const PublicInfoPageScreen({super.key, required this.pageKey});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(publicWebsiteProvider);
    final g = data.globalSettings;
    final f = data.footerSettings;
    final w = MediaQuery.sizeOf(context).width;
    final isWide = w >= 980;
    final dbDoc = data.legalByKey(pageKey);
    if (dbDoc != null && '${dbDoc['content_md'] ?? ''}'.trim().isEmpty) {
      Future.microtask(() => ref.read(publicWebsiteProvider.notifier).ensureFullLoaded());
    }
    final fallbackSpec = _resolveFallback(pageKey);

    final title = '${dbDoc?['title'] ?? fallbackSpec.title}';
    final highlight = dbDoc != null ? '' : fallbackSpec.highlight;
    final subtitle = '${dbDoc?['subtitle'] ?? fallbackSpec.subtitle}';
    final rawMd = '${dbDoc?['content_md'] ?? ''}';
    final badge = '${dbDoc?['badge'] ?? 'OFFICIAL GOVERNANCE'}';
    final effectiveDate = '${dbDoc?['effective_date'] ?? '2026'}';

    final email = '${f['email'] ?? g['email'] ?? 'info@shamiit.com'}';
    final phone = '${f['phone'] ?? g['phone_display'] ?? '+91 95484 50539'}';
    final legalName = '${f['legal_name'] ?? g['legal_name'] ?? 'Shami Innovation and Technologies LLP'}';
    final location = '${f['location'] ?? g['location_full'] ?? 'Greater Noida, Uttar Pradesh, India'}';

    final sections = rawMd.trim().isNotEmpty
        ? _splitMarkdownH2Sections(rawMd)
        : fallbackSpec.sections
            .map((s) => _MarkdownSectionChunk(
                heading: s.$1, body: s.$2, anchorKey: GlobalKey()))
            .toList();

    const policyNav = [
      ('privacy-policy', 'Privacy Policy (DPDP 2023)', '/privacy-policy'),
      ('app-privacy-policy', 'Mobile App Privacy Policy', '/app-privacy-policy'),
      ('terms-of-service', 'Terms & Conditions', '/terms-of-service'),
      ('refund-policy', 'Refund & Cancellation Policy', '/refund-policy'),
      ('disclaimer', 'Legal & AI Disclaimer', '/disclaimer'),
    ];

    final sidebar = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Table of Contents Jump Links
        if (sections.length > 1)
          Container(
            margin: const EdgeInsets.only(bottom: 16),
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: ShamiitPalette.borderLight),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'POLICY CONTENTS',
                  style: ShamiitPalette.sans(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.3,
                    color: ShamiitPalette.violet,
                  ),
                ),
                const SizedBox(height: 12),
                ...sections.asMap().entries.where((e) => e.value.heading.isNotEmpty).map(
                      (e) => Padding(
                        padding: const EdgeInsets.only(bottom: 9),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(8),
                          onTap: () {
                            final ctx = e.value.anchorKey.currentContext;
                            if (ctx != null) {
                              Scrollable.ensureVisible(
                                ctx,
                                duration: const Duration(milliseconds: 360),
                                alignment: 0.08,
                              );
                            }
                          },
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Container(
                                width: 22,
                                height: 22,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: ShamiitPalette.softBg,
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  '${e.key + 1}',
                                  style: ShamiitPalette.sans(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                    color: ShamiitPalette.violet,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  e.value.heading.replaceFirst(RegExp(r'^\d+\.\s*'), ''),
                                  style: ShamiitPalette.sans(
                                    fontSize: 12.8,
                                    fontWeight: FontWeight.w600,
                                    color: ShamiitPalette.ink,
                                    height: 1.4,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
              ],
            ),
          ),

        // Governance Documents Switcher
        Container(
          margin: const EdgeInsets.only(bottom: 16),
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: ShamiitPalette.softBg,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: ShamiitPalette.borderLight),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'GOVERNANCE POLICIES',
                style: ShamiitPalette.sans(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.3,
                  color: ShamiitPalette.inkMuted,
                ),
              ),
              const SizedBox(height: 12),
              ...policyNav.map((p) {
                final isAct = p.$1 == pageKey;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: ShamiitRouteLink(
                    route: p.$3,
                    onTapOverride: () => context.go(p.$3),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 10),
                      decoration: BoxDecoration(
                        color: isAct ? Colors.white : Colors.transparent,
                        borderRadius: BorderRadius.circular(10),
                        border: isAct
                            ? Border.all(
                                color: ShamiitPalette.violet
                                    .withValues(alpha: 0.35))
                            : null,
                      ),
                      child: Row(
                        children: [
                          Icon(
                            isAct
                                ? Icons.check_circle_rounded
                                : Icons.description_outlined,
                            size: 16,
                            color: isAct
                                ? ShamiitPalette.violet
                                : ShamiitPalette.inkMuted,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              p.$2,
                              style: ShamiitPalette.sans(
                                fontSize: 12.8,
                                fontWeight:
                                    isAct ? FontWeight.w800 : FontWeight.w600,
                                color: isAct
                                    ? ShamiitPalette.violet
                                    : ShamiitPalette.ink,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }),
            ],
          ),
        ),

        // Grievance & Compliance Card
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFF0E1430), Color(0xFF1A1442)],
            ),
            borderRadius: BorderRadius.circular(18),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'COMPLIANCE & GRIEVANCE DESK',
                style: ShamiitPalette.sans(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.2,
                  color: ShamiitPalette.cyan,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                legalName,
                style: ShamiitPalette.sans(
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'MCA LLPIN: ${g['llpin'] ?? 'ABZ-3395'}\n$location',
                style: ShamiitPalette.sans(
                  fontSize: 12.2,
                  color: Colors.white70,
                  height: 1.45,
                ),
              ),
              const Divider(height: 22, color: Colors.white12),
              Text(
                '$email\n$phone',
                style: ShamiitPalette.sans(
                  fontSize: 12.8,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                  height: 1.5,
                ),
              ),
            ],
          ),
        ),
      ],
    );

    final mainDoc = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Top Document Summary Banner
        Container(
          margin: const EdgeInsets.only(bottom: 20),
          padding: EdgeInsets.all(isWide ? 24 : 18),
          decoration: BoxDecoration(
            color: ShamiitPalette.softBg,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: ShamiitPalette.borderLight),
          ),
          child: Wrap(
            spacing: 14,
            runSpacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(99),
                      border: Border.all(
                          color: ShamiitPalette.violet.withValues(alpha: 0.28)),
                    ),
                    child: Text(
                      badge,
                      style: ShamiitPalette.sans(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                        color: ShamiitPalette.violet,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    title,
                    style: ShamiitPalette.serif(
                        fontSize: isWide ? 26 : 21, color: ShamiitPalette.ink),
                  ),
                ],
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: ShamiitPalette.borderLight),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'EFFECTIVE DATE',
                      style: ShamiitPalette.sans(
                        fontSize: 9.8,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.1,
                        color: ShamiitPalette.inkMuted,
                      ),
                    ),
                    Text(
                      effectiveDate,
                      style: ShamiitPalette.sans(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                        color: ShamiitPalette.ink,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),

        // Sectioned Editorial Cards
        ...sections.asMap().entries.map((entry) {
          final idx = entry.key;
          final sec = entry.value;
          final numLabel = (idx + 1).toString().padLeft(2, '0');
          return Container(
            key: sec.anchorKey,
            margin: const EdgeInsets.only(bottom: 18),
            padding: EdgeInsets.all(isWide ? 28 : 20),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: ShamiitPalette.borderLight),
              boxShadow: [
                BoxShadow(
                  color: ShamiitPalette.navy.withValues(alpha: 0.03),
                  blurRadius: 18,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (sec.heading.isNotEmpty) ...[
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(
                          color: ShamiitPalette.violet.withValues(alpha: 0.10),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          numLabel,
                          style: ShamiitPalette.sans(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: ShamiitPalette.violet,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          sec.heading.replaceFirst(RegExp(r'^\d+\.\s*'), ''),
                          style: ShamiitPalette.serif(
                            fontSize: isWide ? 22 : 19,
                            color: ShamiitPalette.ink,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const Divider(height: 24),
                ],
                if (sec.body.trim().isNotEmpty)
                  MarkdownBody(
                    data: sec.body,
                    selectable: false,
                    styleSheet: _editorialMarkdownStyle(),
                  ),
              ],
            ),
          );
        }),
      ],
    );

    return ShamiitPublicScaffold(
      activeNav: pageKey == 'blog' ? 'insights' : 'about',
      showCtaBanner: true,
      child: Column(
        children: [
          ShamiitInnerHero(
            breadcrumbs: [('Home', '/'), (title, '/$pageKey')],
            title: title,
            highlight: highlight,
            subtitle: subtitle,
            primaryLabel: 'Contact Legal Desk',
            primaryRoute: '/contact',
            onPrimary: () => shamiitSmartNavigate(context, '/contact'),
            secondaryLabel: 'Software Store',
            secondaryRoute: '/shop',
            onSecondary: () => shamiitSmartNavigate(context, '/shop'),
            stripItems: [
              (Icons.verified_user_outlined, legalName, 'LLPIN: ${g['llpin'] ?? 'ABZ-3395'} • MCA Registered'),
              (Icons.gavel_rounded, badge, 'Effective $effectiveDate'),
            ],
          ),
          Container(
            width: double.infinity,
            color: const Color(0xFFF8FAFC),
            padding: EdgeInsets.symmetric(horizontal: isWide ? 40 : 18, vertical: 52),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1260),
                child: isWide
                    ? Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(width: 310, child: sidebar),
                          const SizedBox(width: 28),
                          Expanded(child: mainDoc),
                        ],
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          mainDoc,
                          const SizedBox(height: 18),
                          sidebar,
                        ],
                      ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  _InfoSpec _resolveFallback(String key) {
    switch (key) {
      case 'terms-of-service':
        return const _InfoSpec(
          title: 'Terms of',
          highlight: 'Service',
          subtitle:
              'Terms governing access to Shami Innovation and Technologies LLP (SHAMIIT) public digital properties and enterprise software agreements.',
          sections: [
            (
              '1. Company Identity & Acceptance',
              'This website is operated by Shami Innovation and Technologies LLP (LLPIN: ABZ-3395), registered in Greater Noida, Uttar Pradesh, India.'
            ),
          ],
        );
      case 'refund-policy':
        return const _InfoSpec(
          title: 'Refund &',
          highlight: 'Cancellation Policy',
          subtitle:
              'Transparent milestone and SaaS subscription refund principles for SHAMIIT clients and B2B partners.',
          sections: [
            (
              'SaaS & Partner Licensing Subscriptions',
              'Billing inquiries can be raised at info@shamiit.com with your invoice or order reference.'
            ),
          ],
        );
      case 'disclaimer':
        return const _InfoSpec(
          title: 'Legal',
          highlight: 'Disclaimer',
          subtitle:
              'Important disclosures regarding experimental R&D initiatives and product availability.',
          sections: [
            (
              'Contact Legal & Compliance',
              'Shami Innovation and Technologies LLP (LLPIN: ABZ-3395) — info@shamiit.com.'
            ),
          ],
        );
      default:
        return const _InfoSpec(
          title: 'Privacy',
          highlight: 'Policy',
          subtitle:
              'How Shami Innovation and Technologies LLP collects, processes and protects personal and enquiry data across SHAMIIT web & mobile apps.',
          sections: [
            (
              'Data Privacy & Security (DPDP Act 2023)',
              'To request correction or deletion of enquiry or candidate records, email info@shamiit.com referencing your submission details.'
            ),
          ],
        );
    }
  }
}

class _InfoSpec {
  final String title;
  final String highlight;
  final String subtitle;
  final List<(String, String)> sections;

  const _InfoSpec({
    required this.title,
    required this.highlight,
    required this.subtitle,
    required this.sections,
  });
}
