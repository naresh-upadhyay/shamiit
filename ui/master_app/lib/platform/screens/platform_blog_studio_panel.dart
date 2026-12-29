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
  final bool canCreate;
  final bool canUpdate;
  final bool canDelete;

  const PlatformBlogStudioPanel({
    super.key,
    required this.blogs,
    required this.commentsSummary,
    required this.onAfterMutation,
    required this.onDeleteBlog,
    this.canCreate = true,
    this.canUpdate = true,
    this.canDelete = true,
  });

  @override
  State<PlatformBlogStudioPanel> createState() =>
      _PlatformBlogStudioPanelState();
}

class _PlatformBlogStudioPanelState extends State<PlatformBlogStudioPanel> {
  int _subTab = 0; // 0: Articles & Publishing, 1: Comments & Replies Moderation
  String _search = '';
  String _catFilter = 'All';
  String _statusFilter = 'All';

  // Comments Moderation state
  bool _loadingComments = false;
  List<Map<String, dynamic>> _comments = [];
  Map<String, dynamic> _commentKpis = {};
  int _commentTotal = 0;
  int _commentPage = 1;
  final int _commentPageSize = 20;
  String _commentStatusFilter = 'all';
  String _commentPostFilter = 'all';
  String _commentSearch = '';
  String _commentSortBy = 'created_at';
  String _commentSortDir = 'DESC';
  final Set<String> _selectedCommentIds = {};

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
        _selectedCommentIds.clear();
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
                  maxLines: 3,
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

  Future<void> _bulkCommentAction(String action) async {
    if (_selectedCommentIds.isEmpty) return;
    try {
      await ApiService().post('/platform/website/blog-comments/bulk-action', {
        'comment_ids': _selectedCommentIds.toList(),
        'action': action,
      });
      await _loadComments();
      await widget.onAfterMutation('Applied "$action" to selected comments.');
    } catch (e) {
      if (mounted) showPlatformToast(context, '$e', isError: true);
    }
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

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Top KPI Row
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            _kpiCard('Total Articles', '$totalPosts', Icons.article_outlined,
                const Color(0xFF6366F1)),
            _kpiCard('Published Live', '$livePosts', Icons.public_rounded,
                const Color(0xFF10B981)),
            _kpiCard('Drafts', '$drafts', Icons.edit_note_rounded,
                const Color(0xFFF59E0B)),
            _kpiCard('Reader Comments', '$totalComments', Icons.forum_outlined,
                const Color(0xFF3B82F6)),
            _kpiCard('Pending Review', '$pendingComments',
                Icons.pending_actions_rounded, const Color(0xFFEC4899)),
            _kpiCard('Article Views', '$totalViews', Icons.visibility_outlined,
                const Color(0xFF8B5CF6)),
          ],
        ),
        const SizedBox(height: 16),

        // Sub-Tab Switcher
        Wrap(
          spacing: 10,
          runSpacing: 10,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            ChoiceChip(
              avatar: const Icon(Icons.edit_document, size: 16),
              label: Text('Articles & Publishing Studio ($totalPosts)'),
              selected: _subTab == 0,
              onSelected: (_) => setState(() => _subTab = 0),
            ),
            ChoiceChip(
              avatar: const Icon(Icons.forum_outlined, size: 16),
              label: Text('Comments & Replies Moderation ($totalComments)'),
              selected: _subTab == 1,
              onSelected: (_) {
                setState(() => _subTab = 1);
                _loadComments();
              },
            ),
          ],
        ),
        const SizedBox(height: 14),

        if (_subTab == 0) _buildArticlesView() else _buildModerationView(),
      ],
    );
  }

  Widget _kpiCard(String label, String value, IconData icon, Color color) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      width: 175,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: cs.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: cs.outlineVariant.withValues(alpha: 0.45)),
      ),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, size: 18, color: color),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(value,
                    style: GoogleFonts.outfit(
                        fontSize: 19, fontWeight: FontWeight.w800)),
                Text(label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 11.5, color: cs.onSurfaceVariant)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildArticlesView() {
    final cats = <String>{'All'};
    for (final b in widget.blogs) {
      cats.add('${b['category'] ?? 'Engineering & AI'}');
    }

    final filtered = widget.blogs.where((b) {
      if (_catFilter != 'All' && '${b['category'] ?? ''}' != _catFilter) {
        return false;
      }
      final isPub = b['is_published'] != false;
      if (_statusFilter == 'Published' && !isPub) return false;
      if (_statusFilter == 'Draft' && isPub) return false;
      if (_search.trim().isNotEmpty) {
        final q = _search.trim().toLowerCase();
        return '${b['title'] ?? ''}'.toLowerCase().contains(q) ||
            '${b['slug'] ?? ''}'.toLowerCase().contains(q) ||
            '${b['focus_keyword'] ?? ''}'.toLowerCase().contains(q) ||
            '${b['author_name'] ?? ''}'.toLowerCase().contains(q);
      }
      return true;
    }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 10,
          crossAxisAlignment: WrapCrossAlignment.center,
          alignment: WrapAlignment.spaceBetween,
          children: [
            SizedBox(
              width: 280,
              child: TextField(
                onChanged: (v) => setState(() => _search = v),
                decoration: const InputDecoration(
                  hintText: 'Search articles, slug, keyword...',
                  prefixIcon: Icon(Icons.search_rounded, size: 18),
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
              ),
            ),
            AppSearchableDropdown<String>.fromMenuItems(
              value: cats.contains(_catFilter) ? _catFilter : 'All',
              compact: true,
              hint: 'Category',
              items: cats
                  .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                  .toList(),
              onChanged: (v) => setState(() => _catFilter = v ?? 'All'),
            ),
            AppSearchableDropdown<String>.fromMenuItems(
              value: _statusFilter,
              compact: true,
              hint: 'Status',
              items: SystemLookupService.instance
                  .cachedLabels(
                    'BLOG_POST_STATUS',
                    includeAll: true,
                    allLabel: 'All',
                    platformMode: true,
                  )
                  .map((s) => DropdownMenuItem(value: s, child: Text(s)))
                  .toList(),
              onChanged: (v) => setState(() => _statusFilter = v ?? 'All'),
            ),
            OutlinedButton.icon(
              onPressed: () {
                setState(() {
                  _search = '';
                  _catFilter = 'All';
                  _statusFilter = 'All';
                });
              },
              icon: const Icon(Icons.restart_alt_rounded, size: 17),
              label: const Text('Reset Filters'),
            ),
            if (widget.canCreate)
              FilledButton.icon(
                onPressed: () => _openBlogStudioDialog(),
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('Create SEO Article'),
              ),
          ],
        ),
        const SizedBox(height: 12),
        if (filtered.isEmpty)
          const Card(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Center(
                  child: Text('No blog articles match the active filters.')),
            ),
          )
        else
          ...filtered.map((b) {
            final isPub = b['is_published'] != false;
            final slug = '${b['slug'] ?? ''}';
            final cCnt = (b['comment_count'] as num?)?.toInt() ?? 0;
            final pCnt = (b['pending_comments_count'] as num?)?.toInt() ?? 0;
            final views = (b['view_count'] as num?)?.toInt() ?? 0;
            final idxStatus = '${b['last_indexed_status'] ?? ''}'.trim();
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
            final seoPct = ((passed / 6) * 100).round();
            return Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 8,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                '${b['title'] ?? ''}',
                                style: const TextStyle(
                                    fontWeight: FontWeight.w800, fontSize: 14.5),
                              ),
                              Chip(
                                label: Text(isPub ? 'Published' : 'Draft',
                                    style: const TextStyle(fontSize: 11)),
                                visualDensity: VisualDensity.compact,
                                backgroundColor: isPub
                                    ? const Color(0xFF10B981)
                                        .withValues(alpha: 0.14)
                                    : Colors.amber.withValues(alpha: 0.16),
                              ),
                              Chip(
                                label: Text('SEO $seoPct%',
                                    style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                        color: seoPct >= 95
                                            ? const Color(0xFF047857)
                                            : (seoPct >= 75
                                                ? const Color(0xFFB45309)
                                                : const Color(0xFFB91C1C)))),
                                visualDensity: VisualDensity.compact,
                                backgroundColor: (seoPct >= 95
                                        ? const Color(0xFF10B981)
                                        : (seoPct >= 75
                                            ? Colors.amber
                                            : Colors.redAccent))
                                    .withValues(alpha: 0.14),
                              ),
                              if (b['is_featured'] == true)
                                Chip(
                                  label: const Text('Featured',
                                      style: TextStyle(fontSize: 11)),
                                  visualDensity: VisualDensity.compact,
                                  backgroundColor: const Color(0xFF853BFF)
                                      .withValues(alpha: 0.12),
                                ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '/blog/$slug/ • ${b['category'] ?? ''} • By ${b['author_name'] ?? 'SHAMIIT'} • ${b['read_time'] ?? ''} • $views views • $cCnt comments${pCnt > 0 ? ' ($pCnt pending)' : ''}'
                            '${idxStatus.isNotEmpty ? ' • IndexNow: $idxStatus' : ''}',
                            style: TextStyle(
                              fontSize: 12,
                              color: Theme.of(context)
                                  .colorScheme
                                  .onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Wrap(
                      spacing: 4,
                      children: [
                        if (isPub && widget.canUpdate)
                          IconButton(
                            tooltip: 'Notify Bing & IndexNow',
                            icon: const Icon(Icons.bolt_rounded,
                                size: 20, color: Color(0xFF0EA5E9)),
                            onPressed: () => _pingSearchEngines(b),
                          ),
                        IconButton(
                          tooltip: 'Open Public Article',
                          icon: const Icon(Icons.open_in_new_rounded, size: 19),
                          onPressed: () => context.go('/blog/$slug'),
                        ),
                        if (widget.canUpdate)
                          IconButton(
                            tooltip: 'Open in Blog Studio',
                            icon: const Icon(Icons.edit_outlined, size: 19),
                            onPressed: () => _openBlogStudioDialog(b),
                          ),
                        if (widget.canDelete)
                          IconButton(
                            tooltip: 'Delete Article',
                            icon: const Icon(Icons.delete_outline,
                                size: 19, color: Colors.redAccent),
                            onPressed: () => widget.onDeleteBlog(
                              '/platform/website/blogs/${b['post_key']}',
                              '${b['title']}',
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          }),
      ],
    );
  }

  Widget _buildModerationView() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 10,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(
              width: 260,
              child: TextField(
                onChanged: (v) {
                  _commentSearch = v;
                  _commentPage = 1;
                },
                onSubmitted: (_) => _loadComments(),
                decoration: InputDecoration(
                  hintText: 'Search author, email, comment...',
                  prefixIcon: const Icon(Icons.search_rounded, size: 18),
                  suffixIcon: IconButton(
                    icon: const Icon(Icons.arrow_forward_rounded, size: 17),
                    onPressed: _loadComments,
                  ),
                  isDense: true,
                  border: const OutlineInputBorder(),
                ),
              ),
            ),
            AppSearchableDropdown<String>.fromMenuItems(
              value: _commentStatusFilter,
              compact: true,
              hint: 'Comment Status',
              items: [
                const DropdownMenuItem(value: 'all', child: Text('All Statuses')),
                ...SystemLookupService.instance
                    .cachedOptions(
                      'BLOG_COMMENT_STATUS',
                      platformMode: true,
                    )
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
                      child: Text(
                        '${b['title'] ?? ''}',
                        overflow: TextOverflow.ellipsis,
                      ),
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
              hint: 'Sort Order',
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
            OutlinedButton.icon(
              onPressed: () {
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
              icon: const Icon(Icons.restart_alt_rounded, size: 17),
              label: const Text('Reset Filters'),
            ),
          ],
        ),
        if (_selectedCommentIds.isNotEmpty) ...[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: const Color(0xFF853BFF).withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Wrap(
              spacing: 10,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text('${_selectedCommentIds.length} selected',
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                if (widget.canUpdate) ...[
                  FilledButton.tonal(
                    onPressed: () => _bulkCommentAction('approve'),
                    child: const Text('Approve'),
                  ),
                  FilledButton.tonal(
                    onPressed: () => _bulkCommentAction('hide'),
                    child: const Text('Hide'),
                  ),
                  FilledButton.tonal(
                    onPressed: () => _bulkCommentAction('spam'),
                    child: const Text('Mark Spam'),
                  ),
                ],
                if (widget.canDelete)
                  TextButton(
                    onPressed: () => _bulkCommentAction('delete'),
                    style: TextButton.styleFrom(foregroundColor: Colors.red),
                    child: const Text('Delete'),
                  ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 12),
        if (_loadingComments)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (_comments.isEmpty)
          const Card(
            child: Padding(
              padding: EdgeInsets.all(28),
              child: Center(
                child: Text(
                  'No reader comments found for the selected filters.',
                ),
              ),
            ),
          )
        else
          ..._comments.map((c) {
            final cid = '${c['id'] ?? ''}';
            final st = '${c['status'] ?? 'approved'}';
            final isStaff = c['is_staff_reply'] == true;
            final isPinned = c['is_pinned'] == true;
            final selected = _selectedCommentIds.contains(cid);
            return Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Checkbox(
                          value: selected,
                          onChanged: (v) => setState(() {
                            if (v == true) {
                              _selectedCommentIds.add(cid);
                            } else {
                              _selectedCommentIds.remove(cid);
                            }
                          }),
                        ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Wrap(
                                spacing: 8,
                                runSpacing: 4,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Text('${c['author_name'] ?? ''}',
                                      style: const TextStyle(
                                          fontWeight: FontWeight.w800)),
                                  Text('(${c['author_email'] ?? ''})',
                                      style: TextStyle(
                                          fontSize: 12,
                                          color: Theme.of(context)
                                              .colorScheme
                                              .onSurfaceVariant)),
                                  Chip(
                                    label: Text(st.toUpperCase(),
                                        style: const TextStyle(fontSize: 10.5)),
                                    visualDensity: VisualDensity.compact,
                                  ),
                                  if (isStaff)
                                    const Chip(
                                      label: Text('SHAMIIT OFFICIAL',
                                          style: TextStyle(fontSize: 10.5)),
                                      visualDensity: VisualDensity.compact,
                                    ),
                                  if (isPinned)
                                    const Chip(
                                      label: Text('PINNED',
                                          style: TextStyle(fontSize: 10.5)),
                                      visualDensity: VisualDensity.compact,
                                    ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'On article: ${c['post_title'] ?? ''}${c['parent_author_name'] != null ? ' • Replying to ${c['parent_author_name']}' : ''}',
                                style: const TextStyle(
                                    fontSize: 12, fontWeight: FontWeight.w600),
                              ),
                              const SizedBox(height: 6),
                              Text('${c['comment_body'] ?? ''}',
                                  style: const TextStyle(fontSize: 13.5)),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        if (widget.canUpdate) ...[
                          FilledButton.tonalIcon(
                            onPressed: () => _staffReplyDialog(c),
                            icon: const Icon(Icons.reply_rounded, size: 16),
                            label: const Text('Reply as Official'),
                          ),
                          if (st != 'approved')
                            OutlinedButton(
                              onPressed: () =>
                                  _moderateComment(cid, status: 'approved'),
                              child: const Text('Approve'),
                            ),
                          if (st != 'hidden')
                            OutlinedButton(
                              onPressed: () =>
                                  _moderateComment(cid, status: 'hidden'),
                              child: const Text('Hide'),
                            ),
                          OutlinedButton(
                            onPressed: () =>
                                _moderateComment(cid, isPinned: !isPinned),
                            child: Text(isPinned ? 'Unpin' : 'Pin'),
                          ),
                          OutlinedButton(
                            onPressed: () =>
                                _moderateComment(cid, status: 'spam'),
                            child: const Text('Spam'),
                          ),
                        ],
                        if (widget.canDelete)
                          TextButton(
                            onPressed: () async {
                              await ApiService().delete(
                                  '/platform/website/blog-comments/$cid');
                              await _loadComments();
                              await widget.onAfterMutation('Comment deleted.');
                            },
                            style: TextButton.styleFrom(
                                foregroundColor: Colors.redAccent),
                            child: const Text('Delete'),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          }),
        if (_commentTotal > _commentPageSize) ...[
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              Text(
                  'Page $_commentPage of ${(_commentTotal + _commentPageSize - 1) ~/ _commentPageSize} ($_commentTotal total)'),
              IconButton(
                onPressed: _commentPage > 1
                    ? () {
                        setState(() => _commentPage--);
                        _loadComments();
                      }
                    : null,
                icon: const Icon(Icons.chevron_left),
              ),
              IconButton(
                onPressed:
                    (_commentPage * _commentPageSize) < _commentTotal
                        ? () {
                            setState(() => _commentPage++);
                            _loadComments();
                          }
                        : null,
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
        ],
      ],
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
