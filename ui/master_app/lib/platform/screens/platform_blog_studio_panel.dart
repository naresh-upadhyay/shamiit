import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shamiit_core/shamiit_core.dart';

/// Enterprise Portal Blog Authoring, SEO Intelligence & Threaded Comments Moderation Studio.
class PlatformBlogStudioPanel extends StatefulWidget {
  final List<Map<String, dynamic>> blogs;
  final Map<String, dynamic> commentsSummary;
  final Future<void> Function(String toastMsg) onAfterMutation;
  final Future<bool> Function(String endpoint, String label) onDeleteBlog;
  final List<Map<String, dynamic>> legalDocs;
  final List<Map<String, dynamic>> faqs;
  final List<Map<String, dynamic>> testimonials;
  final Future<void> Function(Map<String, dynamic> doc)? onEditLegalDoc;
  final Future<void> Function([Map<String, dynamic>? faq])? onEditFaq;
  final Future<void> Function(Map<String, dynamic> faq)? onDeleteFaq;
  final Future<void> Function([Map<String, dynamic>? testimonial])? onEditTestimonial;
  final Future<void> Function(Map<String, dynamic> testimonial)? onDeleteTestimonial;
  final void Function(String route)? onOpenRoute;
  final bool canCreate;
  final bool canUpdate;
  final bool canDelete;

  const PlatformBlogStudioPanel({
    super.key,
    required this.blogs,
    required this.commentsSummary,
    required this.onAfterMutation,
    required this.onDeleteBlog,
    this.legalDocs = const [],
    this.faqs = const [],
    this.testimonials = const [],
    this.onEditLegalDoc,
    this.onEditFaq,
    this.onDeleteFaq,
    this.onEditTestimonial,
    this.onDeleteTestimonial,
    this.onOpenRoute,
    this.canCreate = true,
    this.canUpdate = true,
    this.canDelete = true,
  });

  @override
  State<PlatformBlogStudioPanel> createState() =>
      _PlatformBlogStudioPanelState();
}

class _PlatformBlogStudioPanelState extends State<PlatformBlogStudioPanel> {
  int _subTab = 0; // 0: Articles, 1: Comments, 2: Legal, 3: FAQs, 4: Testimonials
  String _articlesViewMode = 'grid'; // grid | cards
  int _commentSelectionReset = 0;

  // Comments Moderation state
  bool _loadingComments = false;
  List<Map<String, dynamic>> _comments = [];
  Map<String, dynamic> _commentKpis = {};
  int _commentTotal = 0;
  int _commentPage = 1;
  int _commentPageSize = 20;
  String _commentStatusFilter = 'all';
  String _commentPostFilter = 'all';
  String _commentSearch = '';
  String _commentSortBy = 'created_at';
  String _commentSortDir = 'DESC';

  @override
  void initState() {
    super.initState();
    _loadComments();
  }

  Future<void> _loadComments() async {
    setState(() => _loadingComments = true);
    try {
      await SystemLookupService.instance
          .ensureLoaded(platformMode: true)
          .catchError((_) {});
      final q = <String, dynamic>{
        'status': _commentStatusFilter,
        'post_key': _commentPostFilter,
        'sort_by': _commentSortBy,
        'sort_dir': _commentSortDir,
        'page': _commentPage,
        'page_size': _commentPageSize,
      };
      if (_commentSearch.trim().isNotEmpty) q['search'] = _commentSearch.trim();
      final res = await ApiService().get(
        '/platform/website/blog-comments',
        query: q,
        useCache: false,
      );
      final d = Map<String, dynamic>.from(res['data'] as Map? ?? {});
      if (!mounted) return;
      setState(() {
        _comments = (d['items'] as List<dynamic>? ?? [])
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        _commentKpis = Map<String, dynamic>.from(d['kpis'] as Map? ?? {});
        _commentTotal = (d['total'] as num?)?.toInt() ?? _comments.length;
        _commentSelectionReset++;
        _loadingComments = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loadingComments = false);
      showPlatformToast(context, 'Failed to load blog comments: $e',
          isError: true);
    }
  }

  Future<void> _pingSearchEngines(Map<String, dynamic> post) async {
    final postKey = '${post['post_key'] ?? ''}';
    if (postKey.isEmpty) return;
    try {
      final res = await ApiService()
          .post('/platform/website/blogs/$postKey/ping-index', {});
      final d = Map<String, dynamic>.from(res['data'] as Map? ?? {});
      final idxStatus =
          '${(d['indexnow'] as Map?)?['status'] ?? 'Submitted'}';
      await widget.onAfterMutation(
          'Search engines notified for /blog/${post['slug']}/ ($idxStatus)');
    } catch (e) {
      if (mounted) {
        showPlatformToast(context, 'Indexing ping failed: $e', isError: true);
      }
    }
  }

  Future<void> _openBlogStudioDialog([Map<String, dynamic>? existing]) async {
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => _EnterpriseBlogEditorDialog(existing: existing),
    );
    if (saved == true) {
      await widget.onAfterMutation(
          existing == null ? 'New blog published!' : 'Blog article updated!');
      await _loadComments();
    }
  }

  Future<void> _moderateComment(
    String commentId, {
    String? status,
    bool? isPinned,
  }) async {
    try {
      await ApiService().patch(
        '/platform/website/blog-comments/$commentId',
        {
          if (status != null) 'status': status,
          if (isPinned != null) 'is_pinned': isPinned,
        },
      );
      await _loadComments();
      await widget.onAfterMutation('Comment updated.');
    } catch (e) {
      if (mounted) showPlatformToast(context, '$e', isError: true);
    }
  }

  Future<void> _staffReplyDialog(Map<String, dynamic> comment) async {
    final ctrl = TextEditingController();
    final roleCtrl = TextEditingController(text: 'SHAMIIT Official');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Reply to ${comment['author_name']}'),
        content: SizedBox(
          width: 520,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '${comment['comment_body'] ?? ''}',
                  maxLines: 4,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12.5),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: roleCtrl,
                decoration: const InputDecoration(
                  labelText: 'Official Badge Role',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: ctrl,
                maxLines: 4,
                decoration: const InputDecoration(
                  labelText: 'Official Staff Reply *',
                  hintText:
                      'Write a clear, helpful response as SHAMIIT Engineering...',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          FilledButton.icon(
            onPressed: () => Navigator.pop(ctx, true),
            icon: const Icon(Icons.reply_rounded, size: 17),
            label: const Text('Post Official Reply'),
          ),
        ],
      ),
    );
    if (ok != true || ctrl.text.trim().length < 2) return;
    try {
      await ApiService().post(
        '/platform/website/blog-comments/${comment['id']}/reply',
        {
          'comment_body': ctrl.text.trim(),
          'author_role': roleCtrl.text.trim().isEmpty
              ? 'SHAMIIT Official'
              : roleCtrl.text.trim(),
        },
      );
      await _loadComments();
      await widget.onAfterMutation('Official staff reply posted live!');
    } catch (e) {
      if (mounted) showPlatformToast(context, '$e', isError: true);
    }
  }

  Future<void> _bulkCommentAction(
      List<Map<String, dynamic>> selected, String action) async {
    final ids = selected.map((c) => '${c['id'] ?? ''}').where((s) => s.isNotEmpty).toList();
    if (ids.isEmpty) return;
    try {
      await ApiService().post('/platform/website/blog-comments/bulk-action', {
        'comment_ids': ids,
        'action': action,
      });
      await _loadComments();
      await widget.onAfterMutation('Applied "$action" to ${ids.length} comment(s).');
    } catch (e) {
      if (mounted) showPlatformToast(context, '$e', isError: true);
    }
  }

  int _computeSeoPct(Map<String, dynamic> b) {
    final titleStr = '${b['title'] ?? ''}'.trim();
    final seoT = '${b['seo_title'] ?? ''}'.trim().isNotEmpty
        ? '${b['seo_title'] ?? ''}'.trim()
        : '$titleStr | SHAMIIT Insights';
    final seoD = '${b['seo_description'] ?? ''}'.trim().isNotEmpty
        ? '${b['seo_description'] ?? ''}'.trim()
        : '${b['excerpt'] ?? ''}'.trim();
    final mdStr = '${b['content_md'] ?? ''}';
    final kwStr = '${b['focus_keyword'] ?? ''}'.trim().toLowerCase();
    final wCount = RegExp(r'\b\w+\b').allMatches(mdStr).length;
    final passed = [
      titleStr.length >= 10 && titleStr.length <= 110,
      seoT.length >= 20 && seoT.length <= 65,
      seoD.length >= 80 && seoD.length <= 165,
      mdStr.contains('## '),
      wCount >= 300,
      kwStr.isNotEmpty && mdStr.toLowerCase().contains(kwStr),
    ].where((x) => x).length;
    return ((passed / 6) * 100).round();
  }

  void _openRoute(String path) {
    if (widget.onOpenRoute != null) {
      widget.onOpenRoute!(path);
    } else {
      context.go(path);
    }
  }

  Widget _gridActionIcon({
    required String tooltip,
    required IconData icon,
    required VoidCallback onPressed,
    Color? color,
  }) {
    return IconButton(
      tooltip: tooltip,
      icon: Icon(icon, size: 17, color: color),
      visualDensity: VisualDensity.compact,
      padding: const EdgeInsets.all(5),
      constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
      onPressed: onPressed,
    );
  }

  @override
  Widget build(BuildContext context) {
    final totalPosts = widget.blogs.length;
    final livePosts =
        widget.blogs.where((b) => b['is_published'] != false).length;
    final drafts = totalPosts - livePosts;
    final totalViews = widget.blogs.fold<int>(
        0, (s, b) => s + ((b['view_count'] as num?)?.toInt() ?? 0));
    final totalComments = (_commentKpis['total'] ??
            widget.commentsSummary['total_comments'] ??
            0)
        as num;
    final pendingComments = (_commentKpis['pending'] ??
            widget.commentsSummary['pending_comments'] ??
            0)
        as num;
    final hasGovernanceTabs = widget.onEditLegalDoc != null ||
        widget.legalDocs.isNotEmpty ||
        widget.faqs.isNotEmpty ||
        widget.testimonials.isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Top KPI Row filling width responsively (horizontal strip on mobile so grid keeps height)
        LayoutBuilder(
          builder: (context, c) {
            final cards = [
              PlatformKpiCard(
                label: 'Total Articles',
                value: '$totalPosts',
                icon: Icons.article_outlined,
                color: const Color(0xFF6366F1),
              ),
              PlatformKpiCard(
                label: 'Published Live',
                value: '$livePosts',
                icon: Icons.public_rounded,
                color: const Color(0xFF10B981),
              ),
              PlatformKpiCard(
                label: 'Drafts',
                value: '$drafts',
                icon: Icons.edit_note_rounded,
                color: const Color(0xFFF59E0B),
              ),
              PlatformKpiCard(
                label: 'Reader Comments',
                value: '$totalComments',
                icon: Icons.forum_outlined,
                color: const Color(0xFF3B82F6),
              ),
              PlatformKpiCard(
                label: 'Pending Review',
                value: '$pendingComments',
                icon: Icons.pending_actions_rounded,
                color: const Color(0xFFEC4899),
              ),
              PlatformKpiCard(
                label: 'Article Views',
                value: '$totalViews',
                icon: Icons.visibility_outlined,
                color: const Color(0xFF8B5CF6),
              ),
            ];
            if (c.maxWidth < 680) {
              return SizedBox(
                height: 88,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: cards.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 8),
                  itemBuilder: (_, idx) => SizedBox(width: 185, child: cards[idx]),
                ),
              );
            }
            final cols = c.maxWidth >= 1040 ? 6 : 3;
            final w = (c.maxWidth - (cols - 1) * 10) / cols;
            return Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [for (final k in cards) SizedBox(width: w, child: k)],
            );
          },
        ),
        const SizedBox(height: 12),

        // Sub-Tab + View Switcher Bar
        Wrap(
          spacing: 8,
          runSpacing: 8,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                ChoiceChip(
                  avatar: const Icon(Icons.edit_document, size: 15),
                  label: Text('Articles Studio ($totalPosts)'),
                  selected: _subTab == 0,
                  onSelected: (_) => setState(() => _subTab = 0),
                ),
                ChoiceChip(
                  avatar: const Icon(Icons.forum_outlined, size: 15),
                  label: Text('Comments ($totalComments)'),
                  selected: _subTab == 1,
                  onSelected: (_) {
                    setState(() => _subTab = 1);
                    _loadComments();
                  },
                ),
                if (hasGovernanceTabs) ...[
                  ChoiceChip(
                    avatar: const Icon(Icons.gavel_rounded, size: 15),
                    label: Text('Legal Docs (${widget.legalDocs.length})'),
                    selected: _subTab == 2,
                    onSelected: (_) => setState(() => _subTab = 2),
                  ),
                  ChoiceChip(
                    avatar: const Icon(Icons.quiz_outlined, size: 15),
                    label: Text('FAQs (${widget.faqs.length})'),
                    selected: _subTab == 3,
                    onSelected: (_) => setState(() => _subTab = 3),
                  ),
                  ChoiceChip(
                    avatar: const Icon(Icons.format_quote_rounded, size: 15),
                    label: Text('Testimonials (${widget.testimonials.length})'),
                    selected: _subTab == 4,
                    onSelected: (_) => setState(() => _subTab = 4),
                  ),
                ],
              ],
            ),
            if (_subTab == 0)
              Wrap(
                spacing: 6,
                children: [
                  ChoiceChip(
                    avatar: const Icon(Icons.table_rows_outlined, size: 15),
                    label: const Text('Grid'),
                    selected: _articlesViewMode == 'grid',
                    onSelected: (_) => setState(() => _articlesViewMode = 'grid'),
                  ),
                  ChoiceChip(
                    avatar: const Icon(Icons.grid_view_rounded, size: 15),
                    label: const Text('Cards'),
                    selected: _articlesViewMode == 'cards',
                    onSelected: (_) => setState(() => _articlesViewMode = 'cards'),
                  ),
                ],
              ),
          ],
        ),
        const SizedBox(height: 12),

        Expanded(
          child: switch (_subTab) {
            1 => _buildModerationView(),
            2 => _buildLegalDocsGrid(),
            3 => _buildFaqsGrid(),
            4 => _buildTestimonialsGrid(),
            _ => _buildArticlesView(),
          },
        ),
      ],
    );
  }

  Widget _buildArticlesView() {
    final cats = <String>[
      for (final b in widget.blogs) '${b['category'] ?? 'Engineering & AI'}',
    ].toSet().toList()
      ..sort();
    final primary = Theme.of(context).colorScheme.primary;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    if (_articlesViewMode == 'cards') {
      if (widget.blogs.isEmpty) {
        return PlatformEmptyState(
          title: 'No Blog Articles Yet',
          subtitle: 'Create your first SEO-optimized article in the studio.',
          icon: Icons.article_outlined,
          action: widget.canCreate
              ? PlatformPageHeader.primaryButton(
                  onPressed: () => _openBlogStudioDialog(),
                  icon: Icons.add_rounded,
                  label: 'Create SEO Article',
                )
              : null,
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.canCreate)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Align(
                alignment: Alignment.centerRight,
                child: PlatformPageHeader.primaryButton(
                  onPressed: () => _openBlogStudioDialog(),
                  icon: Icons.add_rounded,
                  label: 'Create SEO Article',
                ),
              ),
            ),
          Expanded(
            child: SingleChildScrollView(
              child: LayoutBuilder(
                builder: (ctx, c) {
                  final cols =
                      c.maxWidth >= 1060 ? 3 : (c.maxWidth >= 660 ? 2 : 1);
                  final w = cols == 1
                      ? c.maxWidth
                      : (c.maxWidth - (cols - 1) * 14) / cols;
                  return Wrap(
                    spacing: 14,
                    runSpacing: 14,
                    children: [
                      for (final b in widget.blogs)
                        _buildArticleCard(b, w, isDark, primary),
                    ],
                  );
                },
              ),
            ),
          ),
        ],
      );
    }

    return CommonGrid<Map<String, dynamic>>(
      title: 'SEO Articles & Publishing Studio',
      storageKey: 'cms_blog_articles_grid',
      items: widget.blogs,
      itemKey: (b) => '${b['post_key'] ?? b['slug'] ?? b['title']}',
      defaultPageSize: 10,
      rowHeight: 62,
      searchHint: 'Search title, slug, keyword, author...',
      searchMatcher: (b) =>
          '${b['title'] ?? ''} ${b['slug'] ?? ''} ${b['focus_keyword'] ?? ''} ${b['author_name'] ?? ''} ${b['category'] ?? ''}',
      filters: [
        CommonGridFilter<Map<String, dynamic>>(
          label: 'Category',
          options: cats,
          filterFn: (b, opt) => '${b['category'] ?? ''}' == opt,
        ),
        CommonGridFilter<Map<String, dynamic>>(
          label: 'Status',
          options: const ['Published', 'Draft'],
          filterFn: (b, opt) =>
              opt == 'Published'
                  ? b['is_published'] != false
                  : b['is_published'] == false,
        ),
      ],
      extraCommandActions: [
        if (widget.canCreate)
          PlatformPageHeader.primaryButton(
            onPressed: () => _openBlogStudioDialog(),
            icon: Icons.add_rounded,
            label: 'Create SEO Article',
          ),
      ],
      onRowTap: widget.canUpdate ? (b) => _openBlogStudioDialog(b) : null,
      columns: [
        CommonGridColumn(
          label: 'Article & Slug',
          width: 320,
          compare: (a, b) => '${a['title'] ?? ''}'.compareTo('${b['title'] ?? ''}'),
          cellBuilder: (b) {
            final slug = '${b['slug'] ?? ''}';
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Row(
                  children: [
                    if (b['is_featured'] == true)
                      Container(
                        margin: const EdgeInsets.only(right: 6),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 1.5),
                        decoration: BoxDecoration(
                          color: const Color(0xFF853BFF).withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(5),
                        ),
                        child: const Text('FEATURED',
                            style: TextStyle(
                                fontSize: 9.5,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFF7C3AED))),
                      ),
                    Expanded(
                      child: Text(
                        '${b['title'] ?? ''}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontWeight: FontWeight.w700, fontSize: 13),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  '/blog/$slug/',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.jetBrainsMono(fontSize: 11, color: primary),
                ),
              ],
            );
          },
        ),
        CommonGridColumn(
          label: 'Category & Author',
          width: 210,
          compare: (a, b) =>
              '${a['category'] ?? ''}'.compareTo('${b['category'] ?? ''}'),
          cellBuilder: (b) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                '${b['category'] ?? 'Engineering'}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12),
              ),
              Text(
                'By ${b['author_name'] ?? 'SHAMIIT'} • ${b['read_time'] ?? '5 min'}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 11, color: Colors.grey),
              ),
            ],
          ),
        ),
        CommonGridColumn(
          label: 'SEO Health',
          width: 155,
          compare: (a, b) => _computeSeoPct(a).compareTo(_computeSeoPct(b)),
          cellBuilder: (b) {
            final pct = _computeSeoPct(b);
            final c = pct >= 90
                ? const Color(0xFF10B981)
                : (pct >= 70 ? const Color(0xFFF59E0B) : const Color(0xFFEF4444));
            final idx = '${b['last_indexed_status'] ?? ''}'.trim();
            return Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      'SEO $pct%',
                      style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                          color: c),
                    ),
                    if (idx.isNotEmpty) ...[
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          idx,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 10, color: Color(0xFF0EA5E9)),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 4),
                ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: LinearProgressIndicator(
                    value: pct / 100.0,
                    minHeight: 5,
                    backgroundColor: c.withValues(alpha: 0.16),
                    valueColor: AlwaysStoppedAnimation(c),
                  ),
                ),
              ],
            );
          },
        ),
        CommonGridColumn(
          label: 'Engagement',
          width: 150,
          compare: (a, b) => ((a['view_count'] as num?) ?? 0)
              .compareTo((b['view_count'] as num?) ?? 0),
          cellBuilder: (b) {
            final views = (b['view_count'] as num?)?.toInt() ?? 0;
            final cCnt = (b['comment_count'] as num?)?.toInt() ?? 0;
            final pCnt = (b['pending_comments_count'] as num?)?.toInt() ?? 0;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text('$views views • $cCnt comments',
                    style: const TextStyle(
                        fontSize: 12, fontWeight: FontWeight.w600)),
                Text(
                  pCnt > 0 ? '$pCnt pending moderation' : 'All moderated',
                  style: TextStyle(
                    fontSize: 11,
                    color: pCnt > 0 ? const Color(0xFFF59E0B) : Colors.grey,
                  ),
                ),
              ],
            );
          },
        ),
        CommonGridColumn(
          label: 'Status',
          width: 115,
          cellBuilder: (b) {
            final isPub = b['is_published'] != false;
            return Align(
              alignment: Alignment.centerLeft,
              child: PlatformStatusBadge(isPub ? 'active' : 'pending'),
            );
          },
        ),
        CommonGridColumn(
          label: 'Actions',
          width: 170,
          cellBuilder: (b) {
            final isPub = b['is_published'] != false;
            final slug = '${b['slug'] ?? ''}';
            return Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (isPub && widget.canUpdate)
                  _gridActionIcon(
                    tooltip: 'Notify Bing & IndexNow',
                    icon: Icons.bolt_rounded,
                    color: const Color(0xFF0EA5E9),
                    onPressed: () => _pingSearchEngines(b),
                  ),
                _gridActionIcon(
                  tooltip: 'Open Public Article',
                  icon: Icons.open_in_new_rounded,
                  onPressed: () => _openRoute('/blog/$slug'),
                ),
                if (widget.canUpdate)
                  _gridActionIcon(
                    tooltip: 'Edit in Blog Studio',
                    icon: Icons.edit_outlined,
                    onPressed: () => _openBlogStudioDialog(b),
                  ),
                if (widget.canDelete)
                  _gridActionIcon(
                    tooltip: 'Delete Article',
                    icon: Icons.delete_outline,
                    color: const Color(0xFFEF4444),
                    onPressed: () => widget.onDeleteBlog(
                      '/platform/website/blogs/${b['post_key']}',
                      '${b['title']}',
                    ),
                  ),
              ],
            );
          },
        ),
      ],
      mobileCardBuilder: (mCtx, b) =>
          _buildArticleCard(b, MediaQuery.sizeOf(mCtx).width - 40, isDark, primary),
    );
  }

  Widget _buildArticleCard(
      Map<String, dynamic> b, double width, bool isDark, Color primary) {
    final isPub = b['is_published'] != false;
    final pct = _computeSeoPct(b);
    final slug = '${b['slug'] ?? ''}';
    final seoColor = pct >= 90
        ? const Color(0xFF10B981)
        : (pct >= 70 ? const Color(0xFFF59E0B) : const Color(0xFFEF4444));
    return Container(
      width: width,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF0F172A) : Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isDark ? const Color(0xFF1E293B) : const Color(0xFFE2E8F0),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: primary.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  '${b['category'] ?? 'Article'}',
                  style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      color: primary),
                ),
              ),
              const Spacer(),
              PlatformStatusBadge(isPub ? 'active' : 'pending'),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            '${b['title'] ?? ''}',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.outfit(fontSize: 15.5, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 4),
          Text('/blog/$slug/',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.jetBrainsMono(fontSize: 11, color: Colors.grey)),
          const SizedBox(height: 10),
          Row(
            children: [
              Text('SEO $pct%',
                  style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                      color: seoColor)),
              const SizedBox(width: 8),
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: LinearProgressIndicator(
                    value: pct / 100.0,
                    minHeight: 5,
                    backgroundColor: seoColor.withValues(alpha: 0.16),
                    valueColor: AlwaysStoppedAnimation(seoColor),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'By ${b['author_name'] ?? 'SHAMIIT'} • ${b['read_time'] ?? ''} • ${b['view_count'] ?? 0} views',
            style: const TextStyle(fontSize: 11.5, color: Colors.grey),
          ),
          const Divider(height: 18),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              if (isPub && widget.canUpdate)
                IconButton(
                  tooltip: 'Notify Bing & IndexNow',
                  icon: const Icon(Icons.bolt_rounded,
                      size: 18, color: Color(0xFF0EA5E9)),
                  onPressed: () => _pingSearchEngines(b),
                ),
              IconButton(
                tooltip: 'Open Live',
                icon: const Icon(Icons.open_in_new_rounded, size: 18),
                onPressed: () => _openRoute('/blog/$slug'),
              ),
              if (widget.canUpdate)
                FilledButton.tonalIcon(
                  onPressed: () => _openBlogStudioDialog(b),
                  icon: const Icon(Icons.edit_outlined, size: 15),
                  label: const Text('Edit'),
                ),
              if (widget.canDelete)
                IconButton(
                  tooltip: 'Delete',
                  icon: const Icon(Icons.delete_outline,
                      size: 18, color: Color(0xFFEF4444)),
                  onPressed: () => widget.onDeleteBlog(
                    '/platform/website/blogs/${b['post_key']}',
                    '${b['title']}',
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildModerationView() {
    final primary = Theme.of(context).colorScheme.primary;
    return CommonGrid<Map<String, dynamic>>(
      title: 'Reader Comments & Replies Moderation',
      storageKey: 'cms_blog_comments_grid',
      items: _comments,
      loading: _loadingComments,
      onRefresh: _loadComments,
      itemKey: (c) => '${c['id'] ?? ''}',
      enableSelection: widget.canUpdate || widget.canDelete,
      selectionResetVersion: _commentSelectionReset,
      totalItemsOverride: _commentTotal,
      currentPageOverride: (_commentPage - 1).clamp(0, 9999),
      pageSizeOverride: _commentPageSize,
      onPageChanged: (p) {
        setState(() => _commentPage = p + 1);
        _loadComments();
      },
      onPageSizeChanged: (sz) {
        setState(() {
          _commentPageSize = sz;
          _commentPage = 1;
        });
        _loadComments();
      },
      searchHint: 'Search author, email, comment body...',
      onSearchChanged: (v) {
        _commentSearch = v;
        _commentPage = 1;
        _loadComments();
      },
      rowHeight: 68,
      extraCommandFilters: [
        AppSearchableDropdown<String>.fromMenuItems(
          value: _commentStatusFilter,
          compact: true,
          hint: 'Status',
          items: [
            const DropdownMenuItem(value: 'all', child: Text('All Statuses')),
            ...SystemLookupService.instance
                .cachedOptions('BLOG_COMMENT_STATUS', platformMode: true)
                .map((o) => DropdownMenuItem(value: o.code, child: Text(o.label))),
          ],
          onChanged: (v) {
            setState(() {
              _commentStatusFilter = v ?? 'all';
              _commentPage = 1;
            });
            _loadComments();
          },
        ),
        AppSearchableDropdown<String>.fromMenuItems(
          value: _commentPostFilter,
          compact: true,
          hint: 'Article',
          items: [
            const DropdownMenuItem(value: 'all', child: Text('All Articles')),
            ...widget.blogs.map((b) => DropdownMenuItem(
                  value: '${b['post_key'] ?? ''}',
                  child: Text('${b['title'] ?? ''}', overflow: TextOverflow.ellipsis),
                )),
          ],
          onChanged: (v) {
            setState(() {
              _commentPostFilter = v ?? 'all';
              _commentPage = 1;
            });
            _loadComments();
          },
        ),
        AppSearchableDropdown<String>.fromMenuItems(
          value: '$_commentSortBy:$_commentSortDir',
          compact: true,
          hint: 'Sort',
          items: SystemLookupService.instance
              .cachedOptions('COMMENT_SORT_ORDER', platformMode: true)
              .map((o) => DropdownMenuItem(value: o.code, child: Text(o.label)))
              .toList(),
          onChanged: (v) {
            final parts = (v ?? 'created_at:DESC').split(':');
            setState(() {
              _commentSortBy = parts[0];
              _commentSortDir = parts.length > 1 ? parts[1] : 'DESC';
            });
            _loadComments();
          },
        ),
      ],
      hasActiveFilters: _commentSearch.isNotEmpty ||
          _commentStatusFilter != 'all' ||
          _commentPostFilter != 'all',
      onResetFilters: () {
        setState(() {
          _commentSearch = '';
          _commentStatusFilter = 'all';
          _commentPostFilter = 'all';
          _commentSortBy = 'created_at';
          _commentSortDir = 'DESC';
          _commentPage = 1;
        });
        _loadComments();
      },
      bulkActions: (_, selected) => [
        if (widget.canUpdate) ...[
          FilledButton.tonal(
            onPressed: () => _bulkCommentAction(selected, 'approve'),
            child: const Text('Approve'),
          ),
          FilledButton.tonal(
            onPressed: () => _bulkCommentAction(selected, 'hide'),
            child: const Text('Hide'),
          ),
          FilledButton.tonal(
            onPressed: () => _bulkCommentAction(selected, 'spam'),
            child: const Text('Spam'),
          ),
        ],
        if (widget.canDelete)
          TextButton(
            onPressed: () => _bulkCommentAction(selected, 'delete'),
            style: TextButton.styleFrom(foregroundColor: const Color(0xFFEF4444)),
            child: const Text('Delete'),
          ),
      ],
      columns: [
        CommonGridColumn(
          label: 'Reader',
          width: 210,
          cellBuilder: (c) {
            final isStaff = c['is_staff_reply'] == true;
            final isPinned = c['is_pinned'] == true;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${c['author_name'] ?? ''}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5),
                      ),
                    ),
                    if (isStaff)
                      const Icon(Icons.verified_rounded, size: 14, color: Color(0xFF853BFF)),
                    if (isPinned)
                      const Padding(
                        padding: EdgeInsets.only(left: 4),
                        child: Icon(Icons.push_pin_rounded, size: 13, color: Color(0xFFF59E0B)),
                      ),
                  ],
                ),
                Text(
                  '${c['author_email'] ?? ''}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11, color: Colors.grey),
                ),
              ],
            );
          },
        ),
        CommonGridColumn(
          label: 'Article',
          width: 205,
          cellBuilder: (c) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                '${c['post_title'] ?? ''}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontWeight: FontWeight.w700, fontSize: 12, color: primary),
              ),
              if (c['parent_author_name'] != null)
                Text('Replying to ${c['parent_author_name']}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 11, color: Colors.grey)),
            ],
          ),
        ),
        CommonGridColumn(
          label: 'Comment',
          width: 290,
          cellBuilder: (c) => Text(
            '${c['comment_body'] ?? ''}',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 12.2),
          ),
        ),
        CommonGridColumn(
          label: 'Status',
          width: 115,
          cellBuilder: (c) => Align(
            alignment: Alignment.centerLeft,
            child: PlatformStatusBadge('${c['status'] ?? 'approved'}'),
          ),
        ),
        CommonGridColumn(
          label: 'Actions',
          width: 215,
          cellBuilder: (c) {
            final cid = '${c['id'] ?? ''}';
            final st = '${c['status'] ?? 'approved'}';
            final isPinned = c['is_pinned'] == true;
            return Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (widget.canUpdate) ...[
                  _gridActionIcon(
                    tooltip: 'Reply as Official',
                    icon: Icons.reply_rounded,
                    color: const Color(0xFF6366F1),
                    onPressed: () => _staffReplyDialog(c),
                  ),
                  _gridActionIcon(
                    tooltip: st != 'approved' ? 'Approve' : 'Hide',
                    icon: st != 'approved'
                        ? Icons.check_circle_outline
                        : Icons.visibility_off_outlined,
                    color: st != 'approved'
                        ? const Color(0xFF10B981)
                        : Colors.amber.shade700,
                    onPressed: () => _moderateComment(
                        cid, status: st != 'approved' ? 'approved' : 'hidden'),
                  ),
                  _gridActionIcon(
                    tooltip: isPinned ? 'Unpin' : 'Pin',
                    icon: isPinned
                        ? Icons.push_pin_rounded
                        : Icons.push_pin_outlined,
                    onPressed: () => _moderateComment(cid, isPinned: !isPinned),
                  ),
                  _gridActionIcon(
                    tooltip: 'Mark Spam',
                    icon: Icons.report_gmailerrorred_outlined,
                    color: Colors.orange,
                    onPressed: () => _moderateComment(cid, status: 'spam'),
                  ),
                ],
                if (widget.canDelete)
                  _gridActionIcon(
                    tooltip: 'Delete Comment',
                    icon: Icons.delete_outline,
                    color: const Color(0xFFEF4444),
                    onPressed: () async {
                      await ApiService()
                          .delete('/platform/website/blog-comments/$cid');
                      await _loadComments();
                      await widget.onAfterMutation('Comment deleted.');
                    },
                  ),
              ],
            );
          },
        ),
      ],
      mobileCardBuilder: (_, c) => Card(
        margin: const EdgeInsets.only(bottom: 8),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text('${c['author_name'] ?? ''}',
                        style: const TextStyle(fontWeight: FontWeight.w700)),
                  ),
                  PlatformStatusBadge('${c['status'] ?? 'approved'}'),
                ],
              ),
              const SizedBox(height: 4),
              Text('${c['post_title'] ?? ''}',
                  style: TextStyle(fontSize: 11.5, color: primary)),
              const SizedBox(height: 6),
              Text('${c['comment_body'] ?? ''}',
                  style: const TextStyle(fontSize: 12.5)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildLegalDocsGrid() {
    final primary = Theme.of(context).colorScheme.primary;
    return CommonGrid<Map<String, dynamic>>(
      title: 'Governance & Legal Policies (${widget.legalDocs.length})',
      storageKey: 'cms_legal_docs_grid',
      items: widget.legalDocs,
      itemKey: (d) => '${d['doc_key'] ?? d['slug'] ?? ''}',
      searchHint: 'Search legal document title, slug...',
      searchMatcher: (d) =>
          '${d['title'] ?? ''} ${d['slug'] ?? ''} ${d['badge'] ?? ''}',
      onRowTap: widget.canUpdate && widget.onEditLegalDoc != null
          ? (d) => widget.onEditLegalDoc!(d)
          : null,
      columns: [
        CommonGridColumn(
          label: 'Policy Title',
          width: 280,
          compare: (a, b) => '${a['title'] ?? ''}'.compareTo('${b['title'] ?? ''}'),
          cellBuilder: (d) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text('${d['title'] ?? ''}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
              if ('${d['subtitle'] ?? ''}'.trim().isNotEmpty)
                Text('${d['subtitle']}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 11, color: Colors.grey)),
            ],
          ),
        ),
        CommonGridColumn(
          label: 'Public Route',
          width: 190,
          cellBuilder: (d) => Text('/${d['slug'] ?? ''}',
              style: GoogleFonts.jetBrainsMono(fontSize: 11.5, color: primary)),
        ),
        CommonGridColumn(
          label: 'Compliance Badge',
          width: 170,
          cellBuilder: (d) => Text('${d['badge'] ?? '-'}',
              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12)),
        ),
        CommonGridColumn(
          label: 'Effective Date',
          width: 130,
          cellBuilder: (d) => Text('${d['effective_date'] ?? '2026'}',
              style: const TextStyle(fontSize: 12)),
        ),
        CommonGridColumn(
          label: 'Actions',
          width: 215,
          cellBuilder: (d) => Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                tooltip: 'View Live Policy',
                icon: const Icon(Icons.open_in_new_rounded, size: 17),
                onPressed: () => _openRoute('/${d['slug'] ?? ''}'),
              ),
              if (widget.canUpdate && widget.onEditLegalDoc != null)
                FilledButton.tonalIcon(
                  onPressed: () => widget.onEditLegalDoc!(d),
                  icon: const Icon(Icons.edit_outlined, size: 15),
                  label: const Text('Edit Policy'),
                ),
            ],
          ),
        ),
      ],
      mobileCardBuilder: (_, d) => Card(
        margin: const EdgeInsets.only(bottom: 8),
        child: ListTile(
          title: Text('${d['title'] ?? ''}',
              style: const TextStyle(fontWeight: FontWeight.w700)),
          subtitle: Text('/${d['slug'] ?? ''} • ${d['effective_date'] ?? '2026'}'),
          trailing: widget.canUpdate && widget.onEditLegalDoc != null
              ? IconButton(
                  icon: const Icon(Icons.edit_outlined),
                  onPressed: () => widget.onEditLegalDoc!(d),
                )
              : null,
        ),
      ),
    );
  }

  Widget _buildFaqsGrid() {
    return CommonGrid<Map<String, dynamic>>(
      title: 'Frequently Asked Questions (${widget.faqs.length})',
      storageKey: 'cms_faqs_grid',
      items: widget.faqs,
      itemKey: (f) => '${f['faq_key'] ?? f['question'] ?? ''}',
      searchHint: 'Search FAQ question or answer...',
      searchMatcher: (f) => '${f['question'] ?? ''} ${f['answer'] ?? ''} ${f['faq_key'] ?? ''}',
      extraCommandActions: [
        if (widget.canCreate && widget.onEditFaq != null)
          PlatformPageHeader.primaryButton(
            onPressed: () => widget.onEditFaq!(),
            icon: Icons.add_rounded,
            label: 'Add FAQ',
          ),
      ],
      onRowTap: widget.canUpdate && widget.onEditFaq != null
          ? (f) => widget.onEditFaq!(f)
          : null,
      columns: [
        CommonGridColumn(
          label: 'Question',
          width: 310,
          compare: (a, b) =>
              '${a['question'] ?? ''}'.compareTo('${b['question'] ?? ''}'),
          cellBuilder: (f) => Text(
            '${f['question'] ?? ''}',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5),
          ),
        ),
        CommonGridColumn(
          label: 'Answer Preview',
          width: 390,
          cellBuilder: (f) => Text(
            '${f['answer'] ?? ''}',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 12, color: Colors.grey),
          ),
        ),
        CommonGridColumn(
          label: 'Key',
          width: 150,
          cellBuilder: (f) => Text('${f['faq_key'] ?? ''}',
              style: GoogleFonts.jetBrainsMono(fontSize: 11, color: Colors.grey)),
        ),
        CommonGridColumn(
          label: 'Actions',
          width: 120,
          cellBuilder: (f) => Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.canUpdate && widget.onEditFaq != null)
                IconButton(
                  tooltip: 'Edit FAQ',
                  icon: const Icon(Icons.edit_outlined, size: 17),
                  onPressed: () => widget.onEditFaq!(f),
                ),
              if (widget.canDelete && widget.onDeleteFaq != null)
                IconButton(
                  tooltip: 'Delete FAQ',
                  icon: const Icon(Icons.delete_outline,
                      size: 17, color: Color(0xFFEF4444)),
                  onPressed: () => widget.onDeleteFaq!(f),
                ),
            ],
          ),
        ),
      ],
      mobileCardBuilder: (_, f) => Card(
        margin: const EdgeInsets.only(bottom: 8),
        child: ListTile(
          title: Text('${f['question'] ?? ''}',
              style: const TextStyle(fontWeight: FontWeight.w700)),
          subtitle: Text('${f['answer'] ?? ''}',
              maxLines: 2, overflow: TextOverflow.ellipsis),
        ),
      ),
    );
  }

  Widget _buildTestimonialsGrid() {
    return CommonGrid<Map<String, dynamic>>(
      title: 'Client Testimonials (${widget.testimonials.length})',
      storageKey: 'cms_testimonials_grid',
      items: widget.testimonials,
      itemKey: (t) => '${t['testimonial_key'] ?? t['author_name'] ?? ''}',
      searchHint: 'Search client name, role, quote...',
      searchMatcher: (t) =>
          '${t['author_name'] ?? ''} ${t['author_role'] ?? ''} ${t['quote'] ?? ''}',
      extraCommandActions: [
        if (widget.canCreate && widget.onEditTestimonial != null)
          PlatformPageHeader.primaryButton(
            onPressed: () => widget.onEditTestimonial!(),
            icon: Icons.add_rounded,
            label: 'Add Testimonial',
          ),
      ],
      onRowTap: widget.canUpdate && widget.onEditTestimonial != null
          ? (t) => widget.onEditTestimonial!(t)
          : null,
      columns: [
        CommonGridColumn(
          label: 'Client & Role',
          width: 240,
          compare: (a, b) =>
              '${a['author_name'] ?? ''}'.compareTo('${b['author_name'] ?? ''}'),
          cellBuilder: (t) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text('${t['author_name'] ?? ''}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5)),
              Text('${t['author_role'] ?? ''}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11, color: Colors.grey)),
            ],
          ),
        ),
        CommonGridColumn(
          label: 'Testimonial Quote',
          width: 440,
          cellBuilder: (t) => Text(
            '${t['quote'] ?? ''}',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 12),
          ),
        ),
        CommonGridColumn(
          label: 'Actions',
          width: 120,
          cellBuilder: (t) => Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.canUpdate && widget.onEditTestimonial != null)
                IconButton(
                  tooltip: 'Edit Testimonial',
                  icon: const Icon(Icons.edit_outlined, size: 17),
                  onPressed: () => widget.onEditTestimonial!(t),
                ),
              if (widget.canDelete && widget.onDeleteTestimonial != null)
                IconButton(
                  tooltip: 'Delete Testimonial',
                  icon: const Icon(Icons.delete_outline,
                      size: 17, color: Color(0xFFEF4444)),
                  onPressed: () => widget.onDeleteTestimonial!(t),
                ),
            ],
          ),
        ),
      ],
      mobileCardBuilder: (_, t) => Card(
        margin: const EdgeInsets.only(bottom: 8),
        child: ListTile(
          title: Text('${t['author_name'] ?? ''} — ${t['author_role'] ?? ''}',
              style: const TextStyle(fontWeight: FontWeight.w700)),
          subtitle: Text('${t['quote'] ?? ''}',
              maxLines: 2, overflow: TextOverflow.ellipsis),
        ),
      ),
    );
  }
}

class _EnterpriseBlogEditorDialog extends StatefulWidget {
  final Map<String, dynamic>? existing;

  const _EnterpriseBlogEditorDialog({this.existing});

  @override
  State<_EnterpriseBlogEditorDialog> createState() =>
      _EnterpriseBlogEditorDialogState();
}

class _EnterpriseBlogEditorDialogState
    extends State<_EnterpriseBlogEditorDialog> {
  late final TextEditingController _keyCtrl;
  late final TextEditingController _slugCtrl;
  late final TextEditingController _titleCtrl;
  late final TextEditingController _subCtrl;
  late final TextEditingController _catCtrl;
  late final TextEditingController _authorCtrl;
  late final TextEditingController _authorRoleCtrl;
  late final TextEditingController _pubLabelCtrl;
  late final TextEditingController _readTimeCtrl;
  late final TextEditingController _excerptCtrl;
  late final TextEditingController _mdCtrl;
  late final TextEditingController _tagsCtrl;
  late final TextEditingController _coverCtrl;
  late final TextEditingController _seoTitleCtrl;
  late final TextEditingController _seoDescCtrl;
  late final TextEditingController _focusKwCtrl;
  late final TextEditingController _canonicalCtrl;

  bool _featured = false;
  bool _published = true;
  bool _allowComments = true;
  bool _pingSearch = true;
  String _moderationMode = 'auto_publish';
  bool _autoSlugEnabled = true;
  bool _saving = false;
  bool _uploadingCover = false;
  int _editorView = 2; // 0: Write, 1: Preview, 2: Split

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _autoSlugEnabled = e == null;
    _keyCtrl = TextEditingController(text: '${e?['post_key'] ?? ''}');
    _slugCtrl = TextEditingController(text: '${e?['slug'] ?? ''}');
    _titleCtrl = TextEditingController(text: '${e?['title'] ?? ''}');
    _subCtrl = TextEditingController(text: '${e?['subtitle'] ?? ''}');
    _catCtrl =
        TextEditingController(text: '${e?['category'] ?? 'Engineering & AI'}');
    _authorCtrl = TextEditingController(
        text: '${e?['author_name'] ?? 'SHAMIIT Engineering'}');
    _authorRoleCtrl = TextEditingController(
        text: '${e?['author_role'] ?? 'SHAMIIT Engineering Desk'}');
    _pubLabelCtrl =
        TextEditingController(text: '${e?['published_label'] ?? '2026'}');
    _readTimeCtrl =
        TextEditingController(text: '${e?['read_time'] ?? '5 min read'}');
    _excerptCtrl = TextEditingController(text: '${e?['excerpt'] ?? ''}');
    _mdCtrl = TextEditingController(text: '${e?['content_md'] ?? ''}');
    _tagsCtrl = TextEditingController(
        text: ((e?['tags'] as List<dynamic>? ?? []).map((t) => '$t'))
            .join(', '));
    _coverCtrl =
        TextEditingController(text: '${e?['cover_image_url'] ?? ''}');
    _seoTitleCtrl = TextEditingController(text: '${e?['seo_title'] ?? ''}');
    _seoDescCtrl =
        TextEditingController(text: '${e?['seo_description'] ?? ''}');
    _focusKwCtrl =
        TextEditingController(text: '${e?['focus_keyword'] ?? ''}');
    _canonicalCtrl =
        TextEditingController(text: '${e?['canonical_url'] ?? ''}');

    _featured = e?['is_featured'] == true;
    _published = e?['is_published'] != false;
    _allowComments = e?['allow_comments'] != false;
    _moderationMode = '${e?['moderation_mode'] ?? 'auto_publish'}';
    if (_moderationMode != 'pre_moderate') _moderationMode = 'auto_publish';

    _titleCtrl.addListener(() {
      if (_autoSlugEnabled) {
        final s = _slugify(_titleCtrl.text);
        _slugCtrl.text = s;
        _keyCtrl.text = s;
      }
      setState(() {});
    });
    _mdCtrl.addListener(() {
      final words = RegExp(r'\b\w+\b').allMatches(_mdCtrl.text).length;
      final mins = ((words + 199) ~/ 200).clamp(1, 60);
      if (widget.existing == null) {
        _readTimeCtrl.text = '$mins min read';
      }
      setState(() {});
    });
  }

  @override
  void dispose() {
    for (final c in [
      _keyCtrl,
      _slugCtrl,
      _titleCtrl,
      _subCtrl,
      _catCtrl,
      _authorCtrl,
      _authorRoleCtrl,
      _pubLabelCtrl,
      _readTimeCtrl,
      _excerptCtrl,
      _mdCtrl,
      _tagsCtrl,
      _coverCtrl,
      _seoTitleCtrl,
      _seoDescCtrl,
      _focusKwCtrl,
      _canonicalCtrl,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  String _slugify(String s) => s
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
      .replaceAll(RegExp(r'^-+|-+$'), '');

  void _insertMd(String prefix, [String suffix = '', String placeholder = '']) {
    final sel = _mdCtrl.selection;
    final txt = _mdCtrl.text;
    final start = sel.isValid ? sel.start : txt.length;
    final end = sel.isValid ? sel.end : txt.length;
    final selected = start < end ? txt.substring(start, end) : placeholder;
    final replacement = '$prefix$selected$suffix';
    _mdCtrl.value = TextEditingValue(
      text: txt.replaceRange(start, end, replacement),
      selection: TextSelection.collapsed(offset: start + replacement.length),
    );
  }

  Future<void> _uploadCover() async {
    try {
      final res = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['jpg', 'jpeg', 'png', 'webp'],
        withData: true,
      );
      if (res == null || res.files.isEmpty) return;
      final file = res.files.first;
      if (file.bytes == null) return;
      setState(() => _uploadingCover = true);
      final up = await ApiService().multipartPostBytes(
        '/platform/website/media/upload',
        file.bytes!,
        file.name,
        'file',
      );
      final url = '${(up['data'] as Map?)?['url'] ?? ''}';
      if (url.isNotEmpty && mounted) {
        _coverCtrl.text = url;
        showPlatformToast(context, 'Cover image uploaded!');
      }
    } catch (e) {
      if (mounted) {
        showPlatformToast(context, 'Upload failed: $e', isError: true);
      }
    } finally {
      if (mounted) setState(() => _uploadingCover = false);
    }
  }

  Future<void> _save() async {
    if (_titleCtrl.text.trim().length < 4 ||
        _excerptCtrl.text.trim().length < 10 ||
        _mdCtrl.text.trim().length < 20) {
      showPlatformToast(
        context,
        'Headline (>=4), Excerpt (>=10), and Content (>=20) are required.',
        isError: true,
      );
      return;
    }
    setState(() => _saving = true);
    try {
      final cleanSlug = _slugCtrl.text.trim().isEmpty
          ? _slugify(_titleCtrl.text)
          : _slugify(_slugCtrl.text);
      final cleanKey = _keyCtrl.text.trim().isEmpty
          ? cleanSlug
          : _slugify(_keyCtrl.text);
      final tags = _tagsCtrl.text
          .split(',')
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList();
      await ApiService().post('/platform/website/blogs', {
        'post_key': cleanKey,
        'slug': cleanSlug,
        'title': _titleCtrl.text.trim(),
        'subtitle': _subCtrl.text.trim(),
        'category': _catCtrl.text.trim(),
        'author_name': _authorCtrl.text.trim(),
        'author_role': _authorRoleCtrl.text.trim(),
        'published_label': _pubLabelCtrl.text.trim(),
        'read_time': _readTimeCtrl.text.trim(),
        'excerpt': _excerptCtrl.text.trim(),
        'content_md': _mdCtrl.text.trim(),
        'tags': tags,
        'cover_image_url': _coverCtrl.text.trim(),
        'seo_title': _seoTitleCtrl.text.trim(),
        'seo_description': _seoDescCtrl.text.trim(),
        'canonical_url': _canonicalCtrl.text.trim(),
        'focus_keyword': _focusKwCtrl.text.trim(),
        'allow_comments': _allowComments,
        'moderation_mode': _moderationMode,
        'ping_search_engines': _pingSearch,
        'is_featured': _featured,
        'is_published': _published,
      });
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        showPlatformToast(context, 'Failed to save blog: $e', isError: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final words = RegExp(r'\b\w+\b').allMatches(_mdCtrl.text).length;
    final seoTitle = _seoTitleCtrl.text.trim().isNotEmpty
        ? _seoTitleCtrl.text.trim()
        : '${_titleCtrl.text.trim().isEmpty ? 'Article Headline' : _titleCtrl.text.trim()} | SHAMIIT Insights';
    final seoDesc = _seoDescCtrl.text.trim().isNotEmpty
        ? _seoDescCtrl.text.trim()
        : (_excerptCtrl.text.trim().isEmpty
            ? 'SEO meta description preview appears here for Google & Bing...'
            : _excerptCtrl.text.trim());
    final cleanSlug = _slugCtrl.text.trim().isEmpty
        ? _slugify(_titleCtrl.text)
        : _slugCtrl.text.trim();
    final kw = _focusKwCtrl.text.trim().toLowerCase();
    final checks = [
      ('Headline <= 110 chars', _titleCtrl.text.trim().length >= 10 && _titleCtrl.text.trim().length <= 110),
      ('SEO Title <= 65 chars (${seoTitle.length})', seoTitle.length >= 20 && seoTitle.length <= 65),
      ('Meta Desc 80-165 chars (${seoDesc.length})', seoDesc.length >= 80 && seoDesc.length <= 165),
      ('Article uses H2 headings (## )', _mdCtrl.text.contains('## ')),
      ('Long-form depth >= 300 words ($words)', words >= 300),
      ('Focus keyword present', kw.isNotEmpty && _mdCtrl.text.toLowerCase().contains(kw)),
    ];
    final score = ((checks.where((c) => c.$2).length / checks.length) * 100).round();

    return Dialog(
      insetPadding: const EdgeInsets.all(20),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1180, maxHeight: 820),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    widget.existing == null
                        ? 'Create Enterprise SEO Blog Article'
                        : 'Edit Blog Article & SEO Studio',
                    style: GoogleFonts.outfit(
                        fontSize: 20, fontWeight: FontWeight.w800),
                  ),
                  Wrap(
                    spacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Chip(
                        label: Text('SEO Score: $score%',
                            style: const TextStyle(fontWeight: FontWeight.w700)),
                        backgroundColor: (score >= 70
                                ? const Color(0xFF10B981)
                                : Colors.orange)
                            .withValues(alpha: 0.14),
                      ),
                      IconButton(
                        onPressed: () => Navigator.pop(context, false),
                        icon: const Icon(Icons.close_rounded),
                      ),
                    ],
                  ),
                ],
              ),
              const Divider(),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.only(top: 10),
                  child: LayoutBuilder(
                    builder: (context, bc) {
                      final wide = bc.maxWidth >= 900;
                      final editorPane = Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          TextField(
                            controller: _titleCtrl,
                            decoration: const InputDecoration(
                                labelText: 'Article Headline *',
                                border: OutlineInputBorder()),
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: _slugCtrl,
                                  onChanged: (_) =>
                                      setState(() => _autoSlugEnabled = false),
                                  decoration: const InputDecoration(
                                    labelText: 'SEO URL Slug *',
                                    prefixText: '/blog/',
                                    suffixText: '/',
                                    border: OutlineInputBorder(),
                                    isDense: true,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              IconButton(
                                tooltip: 'Copy live URL',
                                onPressed: () {
                                  Clipboard.setData(ClipboardData(
                                      text: AppConfig.buildPortalUrl(
                                          '/blog/$cleanSlug/')));
                                  showPlatformToast(
                                      context, 'Copied canonical URL');
                                },
                                icon: const Icon(Icons.copy_rounded, size: 18),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          TextField(
                            controller: _excerptCtrl,
                            maxLines: 2,
                            onChanged: (_) => setState(() {}),
                            decoration: const InputDecoration(
                              labelText: 'Summary Excerpt *',
                              border: OutlineInputBorder(),
                            ),
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: _catCtrl,
                                  decoration: const InputDecoration(
                                    labelText: 'Category',
                                    border: OutlineInputBorder(),
                                    isDense: true,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: TextField(
                                  controller: _authorCtrl,
                                  decoration: const InputDecoration(
                                    labelText: 'Author Name',
                                    border: OutlineInputBorder(),
                                    isDense: true,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: TextField(
                                  controller: _readTimeCtrl,
                                  decoration: const InputDecoration(
                                    labelText: 'Read Time',
                                    border: OutlineInputBorder(),
                                    isDense: true,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: _coverCtrl,
                                  decoration: const InputDecoration(
                                    labelText: 'Cover Image URL (OG / Social)',
                                    border: OutlineInputBorder(),
                                    isDense: true,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              OutlinedButton.icon(
                                onPressed: _uploadingCover ? null : _uploadCover,
                                icon: const Icon(Icons.upload_rounded, size: 17),
                                label: Text(_uploadingCover
                                    ? 'Uploading...'
                                    : 'Upload Cover'),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          // Markdown Toolbar + Preview Mode
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              for (final btn in [
                                ('H2', () => _insertMd('\n## ', '\n', 'Section Heading')),
                                ('H3', () => _insertMd('\n### ', '\n', 'Subsection')),
                                ('B', () => _insertMd('**', '**', 'bold text')),
                                ('I', () => _insertMd('*', '*', 'italic')),
                                ('List', () => _insertMd('\n- ', '\n', 'List item')),
                                ('Quote', () => _insertMd('\n> ', '\n', 'Key takeaway')),
                                ('Code', () => _insertMd('`', '`', 'code')),
                                ('Link', () => _insertMd('[', '](/)', 'anchor text')),
                              ])
                                OutlinedButton(
                                  style: OutlinedButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 10, vertical: 6),
                                    minimumSize: Size.zero,
                                  ),
                                  onPressed: btn.$2,
                                  child: Text(btn.$1,
                                      style: const TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w700)),
                                ),
                              const SizedBox(width: 8),
                              SegmentedButton<int>(
                                segments: const [
                                  ButtonSegment(value: 0, label: Text('Write')),
                                  ButtonSegment(value: 2, label: Text('Split')),
                                  ButtonSegment(value: 1, label: Text('Preview')),
                                ],
                                selected: {_editorView},
                                onSelectionChanged: (v) =>
                                    setState(() => _editorView = v.first),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          SizedBox(
                            height: 300,
                            child: Row(
                              children: [
                                if (_editorView != 1)
                                  Expanded(
                                    child: TextField(
                                      controller: _mdCtrl,
                                      maxLines: null,
                                      expands: true,
                                      textAlignVertical: TextAlignVertical.top,
                                      decoration: const InputDecoration(
                                        labelText:
                                            'Article Markdown * (supports ## Headings, **bold**, lists, tables)',
                                        alignLabelWithHint: true,
                                        border: OutlineInputBorder(),
                                      ),
                                    ),
                                  ),
                                if (_editorView == 2) const SizedBox(width: 10),
                                if (_editorView != 0)
                                  Expanded(
                                    child: Container(
                                      padding: const EdgeInsets.all(12),
                                      decoration: BoxDecoration(
                                        color: Theme.of(context)
                                            .colorScheme
                                            .surfaceContainerLowest,
                                        borderRadius: BorderRadius.circular(10),
                                        border: Border.all(
                                          color: Theme.of(context)
                                              .colorScheme
                                              .outlineVariant,
                                        ),
                                      ),
                                      child: SingleChildScrollView(
                                        child: MarkdownBody(
                                          data: _mdCtrl.text.isEmpty
                                              ? '*Live rendered preview appears here...*'
                                              : _mdCtrl.text,
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      );

                      final seoPane = Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // Live Google SERP Preview Card
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                  color: Colors.grey.withValues(alpha: 0.3)),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text('GOOGLE / BING SERP PREVIEW',
                                    style: TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: 1.1,
                                        color: Colors.grey)),
                                const SizedBox(height: 6),
                                Text(AppConfig.buildPortalUrl('/blog/$cleanSlug/'),
                                    style: const TextStyle(
                                        fontSize: 11.5,
                                        color: Color(0xFF006621))),
                                const SizedBox(height: 3),
                                Text(seoTitle,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.w600,
                                        color: Color(0xFF1A0DAB))),
                                const SizedBox(height: 3),
                                Text(seoDesc,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                        fontSize: 12.5,
                                        color: Color(0xFF545454))),
                              ],
                            ),
                          ),
                          const SizedBox(height: 10),
                          TextField(
                            controller: _focusKwCtrl,
                            onChanged: (_) => setState(() {}),
                            decoration: const InputDecoration(
                              labelText: 'Focus Keyword',
                              isDense: true,
                              border: OutlineInputBorder(),
                            ),
                          ),
                          const SizedBox(height: 8),
                          TextField(
                            controller: _seoTitleCtrl,
                            onChanged: (_) => setState(() {}),
                            decoration: const InputDecoration(
                              labelText: 'SEO Title Override (<= 65 chars)',
                              isDense: true,
                              border: OutlineInputBorder(),
                            ),
                          ),
                          const SizedBox(height: 8),
                          TextField(
                            controller: _seoDescCtrl,
                            maxLines: 2,
                            onChanged: (_) => setState(() {}),
                            decoration: const InputDecoration(
                              labelText: 'SEO Meta Description (<= 160 chars)',
                              isDense: true,
                              border: OutlineInputBorder(),
                            ),
                          ),
                          const SizedBox(height: 8),
                          TextField(
                            controller: _tagsCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Tags (comma separated)',
                              isDense: true,
                              border: OutlineInputBorder(),
                            ),
                          ),
                          const SizedBox(height: 10),
                          // SEO Checklist
                          ...checks.map((c) => Padding(
                                padding: const EdgeInsets.only(bottom: 4),
                                child: Row(
                                  children: [
                                    Icon(
                                      c.$2
                                          ? Icons.check_circle_rounded
                                          : Icons.info_outline_rounded,
                                      size: 15,
                                      color: c.$2
                                          ? const Color(0xFF10B981)
                                          : Colors.orange,
                                    ),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: Text(c.$1,
                                          style:
                                              const TextStyle(fontSize: 11.8)),
                                    ),
                                  ],
                                ),
                              )),
                          const Divider(height: 18),
                          AppGradientSwitchListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            title: const Text('Published Live'),
                            value: _published,
                            onChanged: (v) => setState(() => _published = v),
                          ),
                          AppGradientSwitchListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            title: const Text('Featured Post'),
                            value: _featured,
                            onChanged: (v) => setState(() => _featured = v),
                          ),
                          AppGradientSwitchListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            title: const Text('Allow Reader Comments & Replies'),
                            value: _allowComments,
                            onChanged: (v) =>
                                setState(() => _allowComments = v),
                          ),
                          AppSearchableDropdownFormField<String>.fromMenuItems(
                            value: _moderationMode,
                            decoration: const InputDecoration(
                              labelText: 'Comment Moderation Mode',
                              isDense: true,
                              border: OutlineInputBorder(),
                            ),
                            items: SystemLookupService.instance
                                .cachedOptions(
                                  'BLOG_MODERATION_POLICY',
                                  platformMode: true,
                                )
                                .map((o) => DropdownMenuItem(value: o.code, child: Text(o.label)))
                                .toList(),
                            onChanged: (v) => setState(
                                () => _moderationMode = v ?? 'auto_publish'),
                          ),
                          AppGradientSwitchListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            title: const Text('Notify IndexNow (Bing/Search)'),
                            value: _pingSearch,
                            onChanged: (v) => setState(() => _pingSearch = v),
                          ),
                        ],
                      );

                      if (wide) {
                        return Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(flex: 7, child: editorPane),
                            const SizedBox(width: 18),
                            Expanded(flex: 4, child: seoPane),
                          ],
                        );
                      }
                      return Column(
                        children: [
                          editorPane,
                          const SizedBox(height: 16),
                          seoPane,
                        ],
                      );
                    },
                  ),
                ),
              ),
              const Divider(),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed:
                        _saving ? null : () => Navigator.pop(context, false),
                    child: const Text('Cancel'),
                  ),
                  const SizedBox(width: 10),
                  FilledButton.icon(
                    onPressed: _saving ? null : _save,
                    icon: const Icon(Icons.publish_rounded, size: 18),
                    label: Text(_saving
                        ? 'Saving & Indexing...'
                        : (_published ? 'Publish & Update Sitemap' : 'Save Draft')),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
