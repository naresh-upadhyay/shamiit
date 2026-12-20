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
            onPrimary: () => context.go('${blogPage['primary_cta_href'] ?? '/kisan-mitra-moat'}'.replaceAll(RegExp(r'/$'), '')),
            secondaryLabel: '${blogPage['secondary_cta_label'] ?? 'All Products'}',
            onSecondary: () => context.go('${blogPage['secondary_cta_href'] ?? '/products'}'.replaceAll(RegExp(r'/$'), '')),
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

class BlogDetailScreen extends ConsumerWidget {
  final String slug;
  const BlogDetailScreen({super.key, required this.slug});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(publicWebsiteProvider);
    final w = MediaQuery.sizeOf(context).width;
    final isWide = w >= 980;
    final post = data.blogBySlug(slug);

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
    final contentMd = '${post['content_md'] ?? post['excerpt'] ?? ''}';
    final mdSections = _splitMarkdownH2Sections(contentMd);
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
            onPrimary: () => context.go('/start-a-project'),
            secondaryLabel: 'All Articles',
            onSecondary: () => context.go('/blog'),
            heroImageAsset: 'assets/images/hero_solutions_3d.jpg',
            stripItems: [
              (Icons.person_outline_rounded, '${post['author_name'] ?? 'SHAMIIT Engineering'}', 'Author'),
              (Icons.calendar_today_outlined, '${post['published_label'] ?? '2026'}', 'Published'),
              (Icons.schedule_rounded, '${post['read_time'] ?? '6 min read'}', 'Reading Time'),
              (Icons.category_outlined, '${post['category'] ?? 'Engineering'}', 'Topic'),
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
                    const SizedBox(height: 24),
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
            onPrimary: () => context.go('${page['primary_cta_href'] ?? '/start-a-project'}'.replaceAll(RegExp(r'/$'), '')),
            secondaryLabel: '${page['secondary_cta_label'] ?? 'Software Store'}',
            onSecondary: () => context.go('${page['secondary_cta_href'] ?? '/shop'}'.replaceAll(RegExp(r'/$'), '')),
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
            onPrimary: () => context.go('/contact'),
            secondaryLabel: 'Software Store',
            onSecondary: () => context.go('/shop'),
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
