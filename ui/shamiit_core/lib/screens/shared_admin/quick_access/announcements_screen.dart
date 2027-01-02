import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:shamiit_core/shamiit_core.dart';
import 'package:url_launcher/url_launcher.dart';

class AnnouncementsScreen extends ConsumerStatefulWidget {
  final String? initialNoticeId;
  final int initialTabIndex;
  const AnnouncementsScreen({
    super.key,
    this.initialNoticeId,
    this.initialTabIndex = 0,
  });

  @override
  ConsumerState<AnnouncementsScreen> createState() => _AnnouncementsScreenState();
}

class _AdminFormControllers {
  final title = TextEditingController();
  final description = TextEditingController();
  final scheduledAt = TextEditingController();
  final expiresAt = TextEditingController();
  final slug = TextEditingController();
  final summary = TextEditingController();
  final coverImageUrl = TextEditingController();
  final ctaLabel = TextEditingController();
  final ctaUrl = TextEditingController();
  final videoUrl = TextEditingController();
  final seoTitle = TextEditingController();
  final seoDescription = TextEditingController();
  final seoKeywords = TextEditingController();

  void clear() {
    title.clear();
    description.clear();
    scheduledAt.clear();
    expiresAt.clear();
    slug.clear();
    summary.clear();
    coverImageUrl.clear();
    ctaLabel.clear();
    ctaUrl.clear();
    videoUrl.clear();
    seoTitle.clear();
    seoDescription.clear();
    seoKeywords.clear();
  }

  void dispose() {
    title.dispose();
    description.dispose();
    scheduledAt.dispose();
    expiresAt.dispose();
    slug.dispose();
    summary.dispose();
    coverImageUrl.dispose();
    ctaLabel.dispose();
    ctaUrl.dispose();
    videoUrl.dispose();
    seoTitle.dispose();
    seoDescription.dispose();
    seoKeywords.dispose();
  }
}

class _AnnouncementsScreenState extends ConsumerState<AnnouncementsScreen> {
  final _leftScrollController = ScrollController();
  final _rightScrollController = ScrollController();
  final _formControllers = _AdminFormControllers();

  int _activePortalTab = 0;
  bool _isLoading = true;
  bool _isActionLoading = false;
  List<dynamic> _announcements = [];
  List<dynamic> _institutes = [];
  List<dynamic> _roles = [];
  List<dynamic> _recentAnnouncements = [];
  Map<String, dynamic> _stats = {
    "total": 0,
    "published": 0,
    "scheduled": 0,
    "draft": 0,
    "expired": 0,
    "audience_breakdown": {}
  };

  // Pagination & Filtering state
  int _currentPage = 1;
  int _pageSize = 10;
  int _totalRecords = 0;
  String _sortBy = 'created_at';
  bool _sortAsc = false;
  String _searchQuery = "";
  String _selectedStatus = "All Status";
  String _selectedPriority = "All Priority";
  String _selectedAudience = "All Audience";
  String _selectedInstitution = "All Institutions";

  // Create/Edit Announcement state
  bool _isCreatingOrEditing = false;
  bool _deepLinkHandled = false;
  Map<String, dynamic>? _editingAnnouncement;
  List<String> _formAudiences = [];
  String? _formInstituteId; // NULL means 'All Institutions'
  String _formPriority = "Medium";
  String _formStatus = "Draft";
  DateTime? _formScheduledAt;
  DateTime? _formExpiresAt;
  bool _formIsPublic = false;
  bool _formIsPinned = false;
  bool _formIsFeatured = false;
  bool _formNotifySubscribers = true;
  bool _isUploadingMedia = false;
  String _formCategory = 'company_news';
  List<String> _formDivisions = ['corporate'];
  List<Map<String, dynamic>> _formAttachments = [];

  // Bulk & Lookup state
  final Set<String> _selectedAnnIds = {};
  List<String> _statusOptions = [
    "Draft",
    "Published",
    "Scheduled",
    "Archived",
    "Expired"
  ];
  List<String> _priorityOptions = ["Low", "Medium", "High", "Urgent"];
  List<String> _audienceLookupOptions = [];
  List<String> _categoryOptions = [
    'company_news',
    'product_launches',
    'product_updates',
    'partnerships',
    'events',
    'awards',
    'careers',
    'press_releases',
    'important_notices',
    'technology',
    'platform_update',
  ];
  Map<String, String> _categoryLabels = {
    'company_news': 'Company News',
    'product_launches': 'Product Launches',
    'product_updates': 'Product Updates',
    'partnerships': 'Partnerships & Collaborations',
    'events': 'Events & Webinars',
    'awards': 'Awards & Achievements',
    'careers': 'Careers & Recruitment',
    'press_releases': 'Press Releases',
    'important_notices': 'Important Notices',
    'technology': 'Technology & Innovation',
  };
  List<String> _divisionOptions = [
    'corporate',
    'edushamiit',
    'apna_school',
    'meri_gym',
    'apni_coaching',
    'kisan_mitra',
    'offcampuscareer',
    'parth_ai',
    'shamiit_games',
    'custom_ai',
  ];
  Map<String, String> _divisionLabels = {
    'corporate': 'SHAMIIT Corporate (Organization-Wide)',
    'edushamiit': 'EduSHAMIIT Cloud ERP',
    'apna_school': 'Apna School',
    'meri_gym': 'Meri Gym',
    'apni_coaching': 'Apni Coaching',
    'kisan_mitra': 'Kisan Mitra AI',
    'offcampuscareer': 'Offcampuscareer',
    'parth_ai': 'Parth AI (R&D)',
    'shamiit_games': 'SHAMIIT Games',
    'custom_ai': 'Custom Software & AI Services',
  };

  @override
  void initState() {
    super.initState();
    _activePortalTab = ApiService.isPlatformMode
        ? widget.initialTabIndex.clamp(0, 3)
        : 0;
    final perm = ref.read(permissionProvider);
    final user = ref.read(authProvider).userData;
    final sid = user?['institute_id']?.toString();
    if (!ApiService.isPlatformMode && sid != null && sid.isNotEmpty) {
      _selectedInstitution = sid;
    }
    _fetchAnnouncementLookups();
    _fetchStats();
    _fetchAnnouncements();
    _fetchRecentAnnouncements();
    if (ApiService.isPlatformMode && perm.hasCrossInstitutionAccess) {
      _fetchInstitutes();
    } else if (sid != null && sid.isNotEmpty) {
      _institutes = [
        {
          'id': sid,
          'name': user?['institute_name']?.toString() ?? 'My Institute',
        }
      ];
    }
    _fetchRoles();
  }

  Future<void> _fetchAnnouncementLookups() async {
    try {
      final stRes = await ApiService()
          .get('/platform/compat/lookups/code/ANNOUNCEMENT_STATUS', useCache: true);
      final prRes = await ApiService()
          .get('/platform/compat/lookups/code/ANNOUNCEMENT_PRIORITY', useCache: true);
      final auRes = await ApiService()
          .get('/platform/compat/lookups/code/ANNOUNCEMENT_AUDIENCE', useCache: true);
      final catRes = await ApiService()
          .get('/platform/compat/lookups/code/ANNOUNCEMENT_CATEGORY', useCache: false);
      final divRes = await ApiService()
          .get('/platform/compat/lookups/code/SHAMIIT_BUSINESS_DIVISION', useCache: false);
      if (!mounted) return;
      setState(() {
        final st = (stRes['data'] as List? ?? [])
            .map((e) => (e['value_name'] ?? '').toString().trim())
            .where((s) => s.isNotEmpty)
            .toList();
        if (st.isNotEmpty) {
          if (!st.any((s) => s.toLowerCase() == 'archived')) st.add('Archived');
          _statusOptions = st;
        }
        final pr = (prRes['data'] as List? ?? [])
            .map((e) {
              final val = (e['value_name'] ?? '').toString().trim();
              return val.toLowerCase() == 'normal' ? 'Medium' : val;
            })
            .where((s) => s.isNotEmpty)
            .toSet()
            .toList();
        if (pr.isNotEmpty) _priorityOptions = pr;
        final au = (auRes['data'] as List? ?? [])
            .map((e) => (e['value_name'] ?? '').toString().trim())
            .where((s) => s.isNotEmpty)
            .toList();
        if (au.isNotEmpty) _audienceLookupOptions = au;
        final catRows = (catRes['data'] as List? ?? []).whereType<Map>();
        final cats = <String>[];
        final catLbls = <String, String>{};
        for (final row in catRows) {
          final c = (row['value_code'] ?? row['value_name'] ?? '')
              .toString()
              .trim()
              .toLowerCase();
          final l = (row['value_name'] ?? c).toString().trim();
          if (c.isNotEmpty) {
            cats.add(c);
            catLbls[c] = l;
          }
        }
        if (cats.isNotEmpty) {
          _categoryOptions = cats;
          _categoryLabels.addAll(catLbls);
        }
        final divRows = (divRes['data'] as List? ?? []).whereType<Map>();
        final divs = <String>[];
        final divLbls = <String, String>{};
        for (final row in divRows) {
          final c = (row['value_code'] ?? row['value_name'] ?? '')
              .toString()
              .trim()
              .toLowerCase();
          final l = (row['value_name'] ?? c).toString().trim();
          if (c.isNotEmpty) {
            divs.add(c);
            divLbls[c] = l;
          }
        }
        if (divs.isNotEmpty) {
          _divisionOptions = divs;
          _divisionLabels.addAll(divLbls);
        }
      });
    } catch (_) {}
  }

  Future<void> _executeBulkAnnouncementAction(String action) async {
    if (_selectedAnnIds.isEmpty) return;
    if (action == 'delete') {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Delete Selected Announcements'),
          content: Text(
              'Permanently delete ${_selectedAnnIds.length} announcement(s)?'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel')),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Delete', style: TextStyle(color: Colors.white)),
            ),
          ],
        ),
      );
      if (ok != true) return;
    }
    setState(() => _isActionLoading = true);
    try {
      await ApiService().post('/admin/announcements/bulk-action', {
        'announcement_ids': _selectedAnnIds.toList(),
        'action': action,
      });
      if (!mounted) return;
      setState(() {
        _selectedAnnIds.clear();
        _isActionLoading = false;
      });
      _refreshData();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Bulk announcement "$action" completed')),
      );
    } catch (e) {
      if (mounted) {
        setState(() => _isActionLoading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Bulk action failed: $e')),
        );
      }
    }
  }

  Future<void> _fetchRecentAnnouncements() async {
    try {
      final res = await ApiService()
          .get('/admin/announcements?page=1&page_size=4', useCache: false);
      if (res['success'] == true) {
        setState(() {
          _recentAnnouncements = res['data']['announcements'] ?? [];
        });
      }
    } catch (e) {
      print("Error fetching recent announcements: $e");
    }
  }

  void _refreshData() {
    _fetchStats();
    _fetchAnnouncements();
    _fetchRecentAnnouncements();
  }

  @override
  void dispose() {
    _leftScrollController.dispose();
    _rightScrollController.dispose();
    _formControllers.dispose();
    super.dispose();
  }

  Future<void> _fetchStats() async {
    try {
      final res =
          await ApiService().get('/admin/announcements/stats', useCache: false);
      if (res['success'] == true) {
        setState(() {
          _stats = Map<String, dynamic>.from(res['data'] ?? _stats);
        });
      }
    } catch (e) {
      print("Error fetching stats: $e");
    }
  }

  Future<void> _fetchInstitutes() async {
    try {
      final res = await ApiService().get('/admin/institutes');
      if (res['success'] == true) {
        setState(() {
          _institutes = res['data']['institutes'] ?? [];
        });
      }
    } catch (e) {
      print("Error fetching institutes: $e");
    }
  }

  Future<void> _fetchRoles() async {
    try {
      final res = await ApiService().get('/admin/institutes/roles?status=Active');
      if (res['success'] == true && res['data'] != null) {
        final rolesList = List<Map<String, dynamic>>.from(res['data'])
            .where((r) =>
                (r['status'] ?? 'Active').toString().toLowerCase() == 'active')
            .toList();
        setState(() {
          _roles = rolesList;
        });
      }
    } catch (e) {
      print("Error fetching roles: $e");
    }
  }

  Future<void> _fetchAnnouncements() async {
    setState(() {
      _isLoading = true;
    });

    String queryPath =
        '/admin/announcements?page=$_currentPage&page_size=$_pageSize&sort_by=$_sortBy&sort_order=${_sortAsc ? 'asc' : 'desc'}';
    if (_searchQuery.trim().isNotEmpty) {
      queryPath += '&search=${Uri.encodeComponent(_searchQuery.trim())}';
    }
    if (_selectedStatus != "All Status") {
      queryPath += '&status=$_selectedStatus';
    }
    if (_selectedPriority != "All Priority") {
      queryPath += '&priority=$_selectedPriority';
    }
    if (_selectedAudience != "All Audience") {
      queryPath += '&audience=$_selectedAudience';
    }
    if (_selectedInstitution != "All Institutions") {
      queryPath += '&institute_id=$_selectedInstitution';
    }

    try {
      final res = await ApiService().get(queryPath, useCache: false);
      if (res['success'] == true) {
        setState(() {
          _announcements = res['data']['announcements'] ?? [];
          _totalRecords = res['data']['total_records'] ?? 0;
          _isLoading = false;
        });
        if (!_deepLinkHandled && (widget.initialNoticeId ?? '').trim().isNotEmpty) {
          _deepLinkHandled = true;
          final targetId = widget.initialNoticeId!.trim();
          final match = _announcements
              .whereType<Map>()
              .map((m) => Map<String, dynamic>.from(m))
              .where((m) => (m['id'] ?? '').toString() == targetId)
              .firstOrNull;
          if (match != null) {
            _openEditForm(match);
          }
        }
      }
    } catch (e) {
      setState(() {
        _isLoading = false;
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to load announcements: $e')),
        );
      }
    }
  }

  void _openCreateForm() {
    _formControllers.clear();
    setState(() {
      _editingAnnouncement = null;
      _formAudiences = ApiService.isPlatformMode ? ['public'] : [];
      _formInstituteId = null;
      _formPriority = "Medium";
      _formStatus = "Published";
      _formScheduledAt = null;
      _formExpiresAt = null;
      _formIsPublic = ApiService.isPlatformMode;
      _formIsPinned = false;
      _formIsFeatured = false;
      _formNotifySubscribers = true;
      _formDivisions = ['corporate'];
      _formAttachments = [];
      _formCategory = _categoryOptions.contains('company_news')
          ? 'company_news'
          : _categoryOptions.first;
      _isCreatingOrEditing = true;
    });
  }

  String _matchLookupCase(String raw, List<String> opts, {String fallback = ''}) {
    final low = raw.trim().toLowerCase();
    for (final o in opts) {
      if (o.toLowerCase() == low) return o;
    }
    if (low == 'normal') {
      for (final o in opts) {
        if (o.toLowerCase() == 'medium') return o;
      }
    }
    return raw.trim().isNotEmpty ? raw.trim() : fallback;
  }

  void _openEditForm(Map<String, dynamic> announcement) {
    _formControllers.clear();
    _formControllers.title.text = announcement['title'] ?? "";
    _formControllers.description.text = announcement['description'] ?? "";
    _formControllers.slug.text = '${announcement['slug'] ?? ''}';
    _formControllers.summary.text = '${announcement['summary'] ?? ''}';
    _formControllers.coverImageUrl.text =
        '${announcement['cover_image_url'] ?? ''}';
    _formControllers.ctaLabel.text = '${announcement['cta_label'] ?? ''}';
    _formControllers.ctaUrl.text = '${announcement['cta_url'] ?? ''}';
    _formControllers.videoUrl.text = '${announcement['video_url'] ?? ''}';
    _formControllers.seoTitle.text = '${announcement['seo_title'] ?? ''}';
    _formControllers.seoDescription.text =
        '${announcement['seo_description'] ?? ''}';
    _formControllers.seoKeywords.text = '${announcement['seo_keywords'] ?? ''}';

    DateTime? scheduled = announcement['scheduled_at'] != null
        ? DateFormatter.parseUtc(announcement['scheduled_at'])
        : null;
    DateTime? expires = announcement['expires_at'] != null
        ? DateFormatter.parseUtc(announcement['expires_at'])
        : null;

    if (scheduled != null) {
      _formControllers.scheduledAt.text = DateFormatter.formatDateTime(scheduled);
    }
    if (expires != null) {
      _formControllers.expiresAt.text = DateFormatter.formatDateTime(expires);
    }

    setState(() {
      _editingAnnouncement = announcement;
      final rawAudience = announcement['audience'];
      if (rawAudience is List) {
        _formAudiences = List<String>.from(rawAudience);
      } else if (rawAudience is String) {
        _formAudiences = [rawAudience];
      } else {
        _formAudiences = [];
      }
      _formIsPublic = announcement['is_public'] == true ||
          _formAudiences.any((a) => a.toLowerCase() == 'public');
      if (_formIsPublic &&
          !_formAudiences.any((a) => a.toLowerCase() == 'public')) {
        _formAudiences.add('public');
      }
      _formIsPinned = announcement['is_pinned'] == true;
      _formIsFeatured = announcement['is_featured'] == true;
      _formNotifySubscribers = announcement['notify_subscribers'] != false;
      final rawDivs = announcement['division_tags'];
      _formDivisions = rawDivs is List
          ? rawDivs
              .map((d) => d.toString().trim().toLowerCase())
              .where((d) => d.isNotEmpty)
              .toList()
          : ['corporate'];
      if (_formDivisions.isEmpty) _formDivisions = ['corporate'];
      final rawAtts = announcement['attachments'];
      _formAttachments = rawAtts is List
          ? rawAtts
              .whereType<Map>()
              .map((m) => Map<String, dynamic>.from(m))
              .toList()
          : [];
      final cat = '${announcement['category'] ?? 'company_news'}'
          .trim()
          .toLowerCase();
      _formCategory = cat.isNotEmpty ? cat : 'company_news';
      _formInstituteId = announcement['institute_id'];
      _formPriority = _matchLookupCase(
        '${announcement['priority'] ?? 'Medium'}',
        _priorityOptions,
        fallback: 'Medium',
      );
      _formStatus = _matchLookupCase(
        '${announcement['status'] ?? 'Draft'}',
        _statusOptions,
        fallback: 'Draft',
      );
      _formScheduledAt = scheduled;
      _formExpiresAt = expires;
      _isCreatingOrEditing = true;
    });
  }

  Future<void> _saveAnnouncement() async {
    if (_formControllers.title.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Title is required")),
      );
      return;
    }
    if (_formIsPublic &&
        !_formAudiences.any((a) => a.toLowerCase() == 'public')) {
      _formAudiences.add('public');
    }
    if (_formAudiences.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text("At least one audience role must be selected")),
      );
      return;
    }

    setState(() {
      _isActionLoading = true;
    });

    final payload = <String, dynamic>{
      "title": _formControllers.title.text.trim(),
      "description": _formControllers.description.text.trim().isEmpty
          ? null
          : _formControllers.description.text.trim(),
      "audience": _formAudiences,
      "institute_id": _formInstituteId,
      "priority": _formPriority,
      "status": _formStatus,
      "scheduled_at": _formScheduledAt?.toUtc().toIso8601String(),
      "expires_at": _formExpiresAt?.toUtc().toIso8601String(),
      if (ApiService.isPlatformMode) ...{
        "is_public": _formIsPublic,
        "is_pinned": _formIsPinned,
        "is_featured": _formIsFeatured,
        "division_tags": _formDivisions,
        "notify_subscribers": _formNotifySubscribers,
        "category": _formCategory,
        "attachments": _formAttachments,
        if (_formControllers.slug.text.trim().isNotEmpty)
          "slug": _formControllers.slug.text.trim(),
        if (_formControllers.summary.text.trim().isNotEmpty)
          "summary": _formControllers.summary.text.trim(),
        if (_formControllers.coverImageUrl.text.trim().isNotEmpty)
          "cover_image_url": _formControllers.coverImageUrl.text.trim(),
        if (_formControllers.videoUrl.text.trim().isNotEmpty)
          "video_url": _formControllers.videoUrl.text.trim(),
        if (_formControllers.ctaLabel.text.trim().isNotEmpty)
          "cta_label": _formControllers.ctaLabel.text.trim(),
        if (_formControllers.ctaUrl.text.trim().isNotEmpty)
          "cta_url": _formControllers.ctaUrl.text.trim(),
        if (_formControllers.seoTitle.text.trim().isNotEmpty)
          "seo_title": _formControllers.seoTitle.text.trim(),
        if (_formControllers.seoDescription.text.trim().isNotEmpty)
          "seo_description": _formControllers.seoDescription.text.trim(),
        if (_formControllers.seoKeywords.text.trim().isNotEmpty)
          "seo_keywords": _formControllers.seoKeywords.text.trim(),
      },
    };

    try {
      dynamic res;
      if (_editingAnnouncement == null) {
        // Create
        res = await ApiService().post('/admin/announcements', payload);
      } else {
        // Update
        res = await ApiService().put(
            '/admin/announcements/${_editingAnnouncement!['id']}', payload);
      }

      if (res['success'] == true) {
        final queuedEmail = ApiService.isPlatformMode &&
            _formIsPublic &&
            _formStatus.toLowerCase() == 'published' &&
            _formNotifySubscribers;
        setState(() {
          _isCreatingOrEditing = false;
        });
        _refreshData();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(_editingAnnouncement == null
                  ? (queuedEmail
                      ? "Announcement published & subscriber email alert queued!"
                      : "Announcement created successfully!")
                  : (queuedEmail
                      ? "Announcement updated & subscriber email sync queued!"
                      : "Announcement updated successfully!")),
              backgroundColor: const Color(0xFF10B981),
            ),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text("Failed to save announcement: $e"),
              backgroundColor: Colors.redAccent),
        );
      }
    } finally {
      setState(() {
        _isActionLoading = false;
      });
    }
  }

  Future<void> _deleteAnnouncement(String id) async {
    try {
      final res = await ApiService().delete('/admin/announcements/$id');
      if (res['success'] == true) {
        _refreshData();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text("Announcement deleted successfully!"),
              backgroundColor: Color(0xFFEF4444),
            ),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text("Delete failed: $e"),
              backgroundColor: Colors.redAccent),
        );
      }
    }
  }

  Future<void> _pickDateTime(BuildContext context, bool isScheduled) async {
    final date = await showDatePicker(
      context: context,
      initialDate: DateTime.now(),
      firstDate: DateTime.now().subtract(const Duration(days: 365)),
      lastDate: DateTime.now().add(const Duration(days: 365 * 2)),
    );
    if (date == null) return;

    if (!context.mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.now(),
    );
    if (time == null) return;

    final selected =
        DateTime(date.year, date.month, date.day, time.hour, time.minute);
    setState(() {
      if (isScheduled) {
        _formScheduledAt = selected;
        _formControllers.scheduledAt.text =
            DateFormatter.formatDateTime(selected);
      } else {
        _formExpiresAt = selected;
        _formControllers.expiresAt.text =
            DateFormatter.formatDateTime(selected);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final screenWidth = MediaQuery.of(context).size.width;
    final isDesktop = screenWidth > 1100;
    final isMobile = screenWidth < 700;

    final showDesktopSidebar = isDesktop && _activePortalTab == 0;

    return Scaffold(
      backgroundColor:
          isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
      body: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Left Main Panel
          Expanded(
            flex: 7,
            child: SingleChildScrollView(
              controller: _leftScrollController,
              padding: EdgeInsets.all(isMobile ? 14 : 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildHeader(theme, isDark),
                  if (ApiService.isPlatformMode) ...[
                    const SizedBox(height: 14),
                    _buildPortalTabSwitcher(theme, isDark),
                  ],
                  const SizedBox(height: 16),
                  if (_activePortalTab == 1 && ApiService.isPlatformMode)
                    PublicSubscribersAdminTab(
                      onSubscribersChanged: _fetchStats,
                    )
                  else if (_activePortalTab == 2 && ApiService.isPlatformMode)
                    PublicAnnouncementTaxonomiesTab(
                      onTaxonomiesChanged: _fetchAnnouncementLookups,
                    )
                  else if (_activePortalTab == 3 && ApiService.isPlatformMode)
                    const PublicAnnouncementsCmsTab()
                  else ...[
                    _buildMetricsGrid(isDark),
                    const SizedBox(height: 16),
                    _isCreatingOrEditing
                        ? _buildFormCard(theme, isDark)
                        : _buildTableCard(theme, isDark),
                  ],
                ],
              ),
            ),
          ),

          // Right Sidebar Panel (desktop only on main tab)
          if (showDesktopSidebar)
            Container(
              width: 290,
              decoration: BoxDecoration(
                border: Border(
                    left: BorderSide(
                        color:
                            isDark ? Colors.white10 : const Color(0xFFE2E8F0))),
                color: isDark ? const Color(0xFF0B0F19) : Colors.white,
              ),
              child: SingleChildScrollView(
                controller: _rightScrollController,
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildDoughnutCard(isDark),
                    const SizedBox(height: 16),
                    _buildRecentAnnouncements(isDark),
                    const SizedBox(height: 16),
                    _buildQuickActionsCard(isDark),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildPortalTabSwitcher(ThemeData theme, bool isDark) {
    final tabs = [
      (0, 'Announcements Feed', Icons.campaign_rounded, '${_stats['total'] ?? 0}'),
      (
        1,
        'Public Subscribers',
        Icons.mark_email_read_outlined,
        '${_stats['active_subscribers'] ?? 0}'
      ),
      (
        2,
        'Categories & Divisions',
        Icons.category_outlined,
        '${_categoryOptions.length}/${_divisionOptions.length}'
      ),
      (3, 'Customize Public Page', Icons.web_outlined, 'CMS'),
    ];
    final primary = theme.colorScheme.primary;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: tabs.map((t) {
          final selected = _activePortalTab == t.$1;
          return Padding(
            padding: const EdgeInsets.only(right: 8),
            child: InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () {
                setState(() {
                  _activePortalTab = t.$1;
                  if (t.$1 != 0) _isCreatingOrEditing = false;
                });
                if (ApiService.isPlatformMode) {
                  updateTabUrl('/platform/announcements', t.$1);
                  final router = GoRouter.maybeOf(context);
                  final target = '/platform/announcements?tab=${t.$1}';
                  if (router != null &&
                      GoRouterState.of(context).uri.toString() != target) {
                    router.go(target);
                  }
                }
              },
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                decoration: BoxDecoration(
                  color: selected
                      ? primary
                      : (isDark ? const Color(0xFF1E293B) : Colors.white),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: selected
                        ? primary
                        : (isDark ? Colors.white12 : const Color(0xFFE2E8F0)),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(t.$3,
                        size: 16,
                        color: selected
                            ? Colors.white
                            : (isDark
                                ? Colors.white70
                                : const Color(0xFF475569))),
                    const SizedBox(width: 7),
                    Text(
                      t.$2,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: selected
                            ? Colors.white
                            : (isDark
                                ? Colors.white
                                : const Color(0xFF0F172A)),
                      ),
                    ),
                    const SizedBox(width: 7),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 7, vertical: 2),
                      decoration: BoxDecoration(
                        color: selected
                            ? Colors.white.withValues(alpha: 0.22)
                            : primary.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: Text(
                        t.$4,
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          color: selected ? Colors.white : primary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildHeader(ThemeData theme, bool isDark) {
    final titleCol = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Announcements',
          style: TextStyle(
            color: isDark ? Colors.white : const Color(0xFF0F172A),
            fontSize: 22,
            fontWeight: FontWeight.bold,
            fontFamily: 'Outfit',
          ),
        ),
        const SizedBox(height: 4),
        Text(
          ApiService.isPlatformMode
              ? 'Manage internal notices, live /announcements website posts, email subscribers & CMS page customization.'
              : 'Create, manage and publish important announcements for institutions, staff, students and parents.',
          style: TextStyle(
            color: isDark
                ? const Color(0xFF94A3B8)
                : const Color(0xFF64748B),
            fontSize: 12,
          ),
        ),
      ],
    );
    final openPublicBtn = ApiService.isPlatformMode
        ? OutlinedButton.icon(
            onPressed: () {
              final target = Uri.base.scheme.startsWith('http')
                  ? Uri.base.resolve('/announcements')
                  : Uri.parse('https://shamiit.com/announcements');
              launchUrl(target, mode: LaunchMode.externalApplication);
            },
            icon: const Icon(Icons.open_in_new_rounded, size: 15),
            label: const Text('Public /announcements',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8)),
            ),
          )
        : const SizedBox.shrink();
    final bool canCreateAnn = !ApiService.isPlatformMode ||
        ref.watch(permissionProvider).hasPermission('platform.announcements.crud.create');
    final createBtn = (_isCreatingOrEditing || _activePortalTab != 0 || !canCreateAnn)
        ? const SizedBox.shrink()
        : ElevatedButton.icon(
            onPressed: _openCreateForm,
            icon: const Icon(Icons.add_rounded, size: 16, color: Colors.white),
            label: const Text('Create Announcement',
                style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 12)),
            style: ElevatedButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.primary,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8)),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            ),
          );

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 640) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              titleCol,
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (ApiService.isPlatformMode) openPublicBtn,
                  if (!_isCreatingOrEditing && _activePortalTab == 0 && canCreateAnn)
                    createBtn,
                ],
              ),
            ],
          );
        }
        return Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(child: titleCol),
            const SizedBox(width: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (ApiService.isPlatformMode) openPublicBtn,
                if (!_isCreatingOrEditing && _activePortalTab == 0 && canCreateAnn)
                  createBtn,
              ],
            ),
          ],
        );
      },
    );
  }

  Widget _buildMetricsGrid(bool isDark) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        const spacing = 10.0;
        final cards = [
          _buildMetricCard(
            title: "Total",
            value: "${_stats['total']}",
            subtitle: "All time",
            color: Theme.of(context).colorScheme.primary,
            icon: Icons.campaign_rounded,
            isDark: isDark,
          ),
          _buildMetricCard(
            title: "Published",
            value: "${_stats['published']}",
            subtitle: "Live now",
            color: const Color(0xFF3B82F6),
            icon: Icons.send_rounded,
            isDark: isDark,
          ),
          if (ApiService.isPlatformMode) ...[
            _buildMetricCard(
              title: "Public Live",
              value: "${_stats['public_published'] ?? 0}",
              subtitle: "Website",
              color: const Color(0xFF7C3AED),
              icon: Icons.public_rounded,
              isDark: isDark,
            ),
            _buildMetricCard(
              title: "Subscribers",
              value: "${_stats['active_subscribers'] ?? 0}",
              subtitle: "Email alerts",
              color: const Color(0xFF06B6D4),
              icon: Icons.mark_email_read_outlined,
              isDark: isDark,
            ),
          ],
          _buildMetricCard(
            title: "Scheduled",
            value: "${_stats['scheduled']}",
            subtitle: "Upcoming",
            color: const Color(0xFF10B981),
            icon: Icons.timer_rounded,
            isDark: isDark,
          ),
          _buildMetricCard(
            title: "Drafts",
            value: "${_stats['draft']}",
            subtitle: "Unpublished",
            color: const Color(0xFFF59E0B),
            icon: Icons.edit_rounded,
            isDark: isDark,
          ),
          _buildMetricCard(
            title: "Expired",
            value: "${_stats['expired']}",
            subtitle: "Past expiry",
            color: const Color(0xFFEF4444),
            icon: Icons.cancel_rounded,
            isDark: isDark,
          ),
        ];

        final int maxCols = ApiService.isPlatformMode ? 4 : 5;
        final int cols;
        if (width >= 680) {
          cols = maxCols;
        } else if (width >= 480) {
          cols = 3;
        } else if (width >= 310) {
          cols = 2;
        } else {
          cols = 1;
        }

        final double totalSpacing = (cols - 1) * spacing;
        final double cardWidth =
            ((width - totalSpacing) / cols).floorToDouble();

        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children:
              cards.map((c) => SizedBox(width: cardWidth, child: c)).toList(),
        );
      },
    );
  }

  Widget _buildMetricCard({
    required String title,
    required String value,
    required String subtitle,
    required Color color,
    required IconData icon,
    required bool isDark,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
            color: isDark ? Colors.white10 : const Color(0xFFE2E8F0)),
        boxShadow: [
          if (!isDark)
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.02),
              blurRadius: 6,
              offset: const Offset(0, 2),
            ),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(9),
            ),
            child: Icon(icon, color: color, size: 17),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  value,
                  style: TextStyle(
                    color: isDark ? Colors.white : const Color(0xFF0F172A),
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    fontFamily: 'Outfit',
                    height: 1.1,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  title,
                  style: TextStyle(
                    color: isDark
                        ? const Color(0xFF94A3B8)
                        : const Color(0xFF64748B),
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                  overflow: TextOverflow.ellipsis,
                  maxLines: 1,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTableCard(ThemeData theme, bool isDark) {
    final filteredAnnouncements = _announcements;

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
            color: isDark ? Colors.white10 : const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildFilterBar(theme, isDark),
          if (_selectedAnnIds.isNotEmpty) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                color: Theme.of(context)
                    .colorScheme
                    .primary
                    .withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: Theme.of(context)
                      .colorScheme
                      .primary
                      .withValues(alpha: 0.25),
                ),
              ),
              child: Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    '${_selectedAnnIds.length} announcement(s) selected',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                  ),
                  TextButton.icon(
                    onPressed: _isActionLoading
                        ? null
                        : () => _executeBulkAnnouncementAction('publish'),
                    icon: const Icon(Icons.publish_rounded, size: 14),
                    label:
                        const Text('Publish', style: TextStyle(fontSize: 11)),
                  ),
                  TextButton.icon(
                    onPressed: _isActionLoading
                        ? null
                        : () => _executeBulkAnnouncementAction('archive'),
                    icon: const Icon(Icons.archive_outlined, size: 14),
                    label:
                        const Text('Archive', style: TextStyle(fontSize: 11)),
                  ),
                  if (_selectedStatus.toLowerCase() == 'archived')
                    TextButton.icon(
                      onPressed: _isActionLoading
                          ? null
                          : () => _executeBulkAnnouncementAction('draft'),
                      icon: const Icon(Icons.restore_from_trash_rounded, size: 14, color: Color(0xFF10B981)),
                      label: const Text('Restore',
                          style: TextStyle(fontSize: 11, color: Color(0xFF10B981))),
                    ),
                  TextButton.icon(
                    onPressed: _isActionLoading
                        ? null
                        : () => _executeBulkAnnouncementAction('delete'),
                    icon: const Icon(Icons.delete_outline,
                        size: 14, color: Colors.redAccent),
                    label: const Text('Delete',
                        style:
                            TextStyle(fontSize: 11, color: Colors.redAccent)),
                  ),
                  TextButton(
                    onPressed: () => setState(() => _selectedAnnIds.clear()),
                    child: const Text('Clear', style: TextStyle(fontSize: 11)),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 20),
          _isLoading
              ? SizedBox(
                  height: 300,
                  child: Center(
                      child: CircularProgressIndicator(
                          color: Theme.of(context).colorScheme.primary)),
                )
              : LayoutBuilder(
                  builder: (context, constraints) {
                    final tableWidth = constraints.maxWidth < 990
                        ? 990.0
                        : constraints.maxWidth;
                    final pageIds = filteredAnnouncements
                        .map((a) => (a['id'] ?? '').toString())
                        .where((id) => id.isNotEmpty)
                        .toList();
                    final allChecked = pageIds.isNotEmpty &&
                        pageIds.every((id) => _selectedAnnIds.contains(id));
                    return SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: SizedBox(
                        width: tableWidth,
                        child: ResizableTable(
                          columnWidths: const {
                            0: FixedColumnWidth(40),
                            1: FlexColumnWidth(2.6),
                            2: FlexColumnWidth(1.0),
                            3: FlexColumnWidth(1.6),
                            4: FlexColumnWidth(0.9),
                            5: FlexColumnWidth(1.0),
                            6: FlexColumnWidth(1.6),
                            7: FlexColumnWidth(1.5),
                          },
                          children: [
                            TableRow(
                              decoration: BoxDecoration(
                                border: Border(
                                    bottom: BorderSide(
                                        color: isDark
                                            ? Colors.white10
                                            : const Color(0xFFF1F5F9))),
                              ),
                              children: [
                                Padding(
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 4),
                                  child: Checkbox(
                                    value: allChecked,
                                    onChanged: (checked) {
                                      setState(() {
                                        if (checked == true) {
                                          _selectedAnnIds.addAll(pageIds);
                                        } else {
                                          _selectedAnnIds.removeAll(pageIds);
                                        }
                                      });
                                    },
                                  ),
                                ),
                                _buildSortableHeader("Title", "title"),
                                const Padding(
                                    padding: EdgeInsets.symmetric(vertical: 12),
                                    child: Text("Audience",
                                        style: TextStyle(
                                            fontWeight: FontWeight.bold,
                                            fontSize: 11,
                                            color: Color(0xFF64748B)))),
                                _buildSortableHeader(
                                    "Partner Org", "institute_id"),
                                _buildSortableHeader("Priority", "priority"),
                                _buildSortableHeader("Status", "status"),
                                _buildSortableHeader(
                                    "Published / Scheduled On", "created_at"),
                                const Padding(
                                    padding: EdgeInsets.symmetric(vertical: 12),
                                    child: Text("Actions",
                                        style: TextStyle(
                                            fontWeight: FontWeight.bold,
                                            fontSize: 11,
                                            color: Color(0xFF64748B)))),
                              ],
                            ),
                            ...filteredAnnouncements.map((ann) {
                              final annId = (ann['id'] ?? '').toString();
                              final isChecked = _selectedAnnIds.contains(annId);
                              return TableRow(
                                decoration: BoxDecoration(
                                  color: isChecked
                                      ? Theme.of(context)
                                          .colorScheme
                                          .primary
                                          .withValues(alpha: 0.04)
                                      : null,
                                  border: Border(
                                      bottom: BorderSide(
                                          color: isDark
                                              ? Colors.white10
                                              : const Color(0xFFF1F5F9))),
                                ),
                                children: [
                                  Padding(
                                    padding:
                                        const EdgeInsets.symmetric(vertical: 8),
                                    child: Checkbox(
                                      value: isChecked,
                                      onChanged: annId.isEmpty
                                          ? null
                                          : (checked) {
                                              setState(() {
                                                if (checked == true) {
                                                  _selectedAnnIds.add(annId);
                                                } else {
                                                  _selectedAnnIds.remove(annId);
                                                }
                                              });
                                            },
                                    ),
                                  ),
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                        vertical: 12),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            if (ann['is_pinned'] == true) ...[
                                              const Icon(
                                                  Icons.push_pin_rounded,
                                                  size: 13,
                                                  color: Color(0xFF7C3AED)),
                                              const SizedBox(width: 4),
                                            ],
                                            Expanded(
                                              child: Text(
                                                ann['title'] ?? "",
                                                style: const TextStyle(
                                                    fontWeight: FontWeight.bold,
                                                    fontSize: 12),
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          ann['summary'] ??
                                              ann['description'] ??
                                              "No description",
                                          style: const TextStyle(
                                              fontSize: 10,
                                              color: Color(0xFF64748B)),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                        if (ann['is_public'] == true) ...[
                                          const SizedBox(height: 5),
                                          Wrap(
                                            spacing: 6,
                                            runSpacing: 4,
                                            children: [
                                              Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                        horizontal: 6,
                                                        vertical: 2),
                                                decoration: BoxDecoration(
                                                  color: const Color(0xFF7C3AED)
                                                      .withValues(alpha: 0.12),
                                                  borderRadius:
                                                      BorderRadius.circular(4),
                                                ),
                                                child: Text(
                                                  'PUBLIC • ${(ann['category'] ?? 'update').toString().toUpperCase()}',
                                                  style: const TextStyle(
                                                      fontSize: 9,
                                                      fontWeight:
                                                          FontWeight.bold,
                                                      color: Color(0xFF7C3AED)),
                                                ),
                                              ),
                                              Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                        horizontal: 6,
                                                        vertical: 2),
                                                decoration: BoxDecoration(
                                                  color: const Color(0xFF0EA5E9)
                                                      .withValues(alpha: 0.12),
                                                  borderRadius:
                                                      BorderRadius.circular(4),
                                                ),
                                                child: Text(
                                                  '${ann['email_sent_count'] ?? 0} sent',
                                                  style: const TextStyle(
                                                      fontSize: 9,
                                                      fontWeight:
                                                          FontWeight.bold,
                                                      color: Color(0xFF0284C7)),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                        vertical: 12),
                                    child:
                                        _buildAudienceBadges(ann['audience']),
                                  ),
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                        vertical: 12),
                                    child: Text(
                                      ann['institute'] != null
                                          ? ann['institute']['name']
                                          : "All Partner Orgs",
                                      style: TextStyle(
                                          fontSize: 11,
                                          color: ann['institute'] != null
                                              ? null
                                              : const Color(0xFF64748B)),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                        vertical: 12),
                                    child: _buildPriorityBadge(ann['priority']),
                                  ),
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                        vertical: 12),
                                    child: _buildStatusBadge(ann['status']),
                                  ),
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                        vertical: 12),
                                    child: Text(
                                      _formatDate(ann),
                                      style: const TextStyle(fontSize: 11),
                                    ),
                                  ),
                                  Padding(
                                    padding:
                                        const EdgeInsets.symmetric(vertical: 8),
                                    child: Wrap(
                                      spacing: 2,
                                      children: [
                                        if (ApiService.isPlatformMode &&
                                            ann['is_public'] == true) ...[
                                          if (ref.read(permissionProvider).hasPermission('platform.announcements.crud.update'))
                                            IconButton(
                                              padding: EdgeInsets.zero,
                                              constraints: const BoxConstraints(
                                                  minWidth: 28, minHeight: 28),
                                              icon: const Icon(
                                                  Icons.forward_to_inbox_rounded,
                                                  size: 15,
                                                  color: Color(0xFF7C3AED)),
                                              onPressed: () =>
                                                  _triggerManualEmailBlast(ann),
                                              tooltip:
                                                  "Send Email Alert to Subscribers",
                                            ),
                                          IconButton(
                                            padding: EdgeInsets.zero,
                                            constraints: const BoxConstraints(
                                                minWidth: 28, minHeight: 28),
                                            icon: const Icon(
                                                Icons.fact_check_outlined,
                                                size: 15,
                                                color: Color(0xFF0EA5E9)),
                                            onPressed: () =>
                                                _showDeliveryLogDialog(ann),
                                            tooltip: "Email Delivery Log",
                                          ),
                                        ],
                                        if ('${ann['status'] ?? ''}'.toLowerCase() == 'archived' &&
                                            (!ApiService.isPlatformMode ||
                                                ref.read(permissionProvider).hasPermission('platform.announcements.crud.update')))
                                          IconButton(
                                            padding: EdgeInsets.zero,
                                            constraints: const BoxConstraints(
                                                minWidth: 28, minHeight: 28),
                                            icon: const Icon(
                                                Icons.restore_from_trash_rounded,
                                                size: 16,
                                                color: Color(0xFF10B981)),
                                            onPressed: () async {
                                              await ApiService().put('/admin/announcements/${ann['id']}', {'status': 'Draft'});
                                              _refreshData();
                                            },
                                            tooltip: "Restore to Draft",
                                          ),
                                        if (!ApiService.isPlatformMode ||
                                            ref.read(permissionProvider).hasPermission('platform.announcements.crud.update'))
                                          IconButton(
                                            padding: EdgeInsets.zero,
                                            constraints: const BoxConstraints(
                                                minWidth: 28, minHeight: 28),
                                            icon: Icon(Icons.edit_rounded,
                                                size: 15,
                                                color: Theme.of(context)
                                                    .colorScheme
                                                    .primary),
                                            onPressed: () => _openEditForm(ann),
                                            tooltip: "Edit",
                                          ),
                                        if (!ApiService.isPlatformMode ||
                                            ref.read(permissionProvider).hasPermission('platform.announcements.crud.delete'))
                                          IconButton(
                                            padding: EdgeInsets.zero,
                                            constraints: const BoxConstraints(
                                                minWidth: 28, minHeight: 28),
                                            icon: const Icon(
                                                Icons.delete_outline_rounded,
                                                size: 15,
                                                color: Color(0xFFEF4444)),
                                            onPressed: () =>
                                                _showConfirmDelete(ann['id']),
                                            tooltip: "Delete",
                                          ),
                                      ],
                                    ),
                                  ),
                                ],
                              );
                            }),
                          ],
                        ),
                      ),
                    );
                  },
                ),
          const SizedBox(height: 20),
          _buildPaginationFooter(isDark),
        ],
      ),
    );
  }

  Widget _buildFilterBar(ThemeData theme, bool isDark) {
    return Wrap(
      spacing: 12,
      runSpacing: 12,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Container(
          width: 220,
          height: 36,
          decoration: BoxDecoration(
            color: isDark ? Colors.white10 : const Color(0xFFF8FAFC),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
                color: isDark ? Colors.white10 : const Color(0xFFE2E8F0)),
          ),
          child: TextField(
            onChanged: (val) {
              setState(() {
                _searchQuery = val;
                _currentPage = 1;
              });
              _fetchAnnouncements();
            },
            decoration: const InputDecoration(
              hintText: "Search announcements...",
              hintStyle: TextStyle(fontSize: 11, color: Colors.grey),
              prefixIcon:
                  Icon(Icons.search_rounded, size: 14, color: Colors.grey),
              border: InputBorder.none,
              contentPadding:
                  EdgeInsets.symmetric(horizontal: 10, vertical: 10),
            ),
            style: const TextStyle(fontSize: 12),
          ),
        ),
        _buildDropdownFilter(
          _selectedStatus,
          ["All Status", ..._statusOptions],
          (val) {
            if (val != null) {
              setState(() {
                _selectedStatus = val;
                _currentPage = 1;
              });
              _fetchAnnouncements();
            }
          },
          theme,
          isDark,
        ),
        if (ApiService.isPlatformMode)
          _buildDropdownFilter(
            _selectedInstitution,
            ["All Institutions", "Global"] +
                _institutes.map((s) => s['id'].toString()).toList(),
            (val) {
              if (val != null) {
                setState(() {
                  _selectedInstitution = val;
                  _currentPage = 1;
                });
                _fetchAnnouncements();
              }
            },
            theme,
            isDark,
            displayMapper: (id) {
              if (id == "All Institutions") return "All Partner Orgs";
              if (id == "Global") return id;
              final match = _institutes.firstWhere((s) => s['id'].toString() == id,
                  orElse: () => null);
              return match != null ? match['name'].toString() : id;
            },
          ),
        _buildDropdownFilter(
          _selectedAudience,
          {
            "All Audience",
            ..._roles.map((r) => r['name'].toString()),
            ..._audienceLookupOptions,
            "public",
          }.toList(),
          (val) {
            if (val != null) {
              setState(() {
                _selectedAudience = val;
                _currentPage = 1;
              });
              _fetchAnnouncements();
            }
          },
          theme,
          isDark,
          displayMapper: (aud) {
            if (aud == "All Audience") return aud;
            return aud.toUpperCase();
          },
        ),
        _buildDropdownFilter(
          _selectedPriority,
          ["All Priority", ..._priorityOptions],
          (val) {
            if (val != null) {
              setState(() {
                _selectedPriority = val;
                _currentPage = 1;
              });
              _fetchAnnouncements();
            }
          },
          theme,
          isDark,
        ),
      ],
    );
  }

  Widget _buildDropdownFilter(
    String value,
    List<String> items,
    void Function(String?) onChanged,
    ThemeData theme,
    bool isDark, {
    String Function(String)? displayMapper,
  }) {
    final activeValue =
        items.contains(value) ? value : (items.isNotEmpty ? items.first : null);

    return Container(
      height: 36,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: isDark ? Colors.white10 : const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
            color: isDark ? Colors.white10 : const Color(0xFFE2E8F0)),
      ),
      child: DropdownButtonHideUnderline(
        child: AppSearchableDropdown<String>.fromMenuItems(
          value: activeValue,
          dropdownColor: isDark ? const Color(0xFF1E293B) : Colors.white,
          style: TextStyle(
              color: isDark ? Colors.white : const Color(0xFF0F172A),
              fontSize: 11,
              fontWeight: FontWeight.bold),
          onChanged: onChanged,
          items: items.map((String item) {
            return DropdownMenuItem<String>(
              value: item,
              child: Text(displayMapper != null ? displayMapper(item) : item),
            );
          }).toList(),
        ),
      ),
    );
  }

  Widget _buildSortableHeader(String label, String colKey) {
    final isActive = _sortBy == colKey;
    return InkWell(
      onTap: () {
        setState(() {
          if (_sortBy == colKey) {
            _sortAsc = !_sortAsc;
          } else {
            _sortBy = colKey;
            _sortAsc = colKey != 'created_at';
          }
          _currentPage = 1;
        });
        _fetchAnnouncements();
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                label,
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 11,
                  color: isActive
                      ? Theme.of(context).colorScheme.primary
                      : const Color(0xFF64748B),
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: 4),
            Icon(
              isActive
                  ? (_sortAsc
                      ? Icons.arrow_upward_rounded
                      : Icons.arrow_downward_rounded)
                  : Icons.unfold_more_rounded,
              size: 13,
              color: isActive
                  ? Theme.of(context).colorScheme.primary
                  : const Color(0xFF94A3B8),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAudienceBadges(dynamic audienceData) {
    List<dynamic> audiences = [];
    if (audienceData is List) {
      audiences = audienceData;
    } else if (audienceData is String) {
      audiences = [audienceData];
    }
    if (audiences.isEmpty) {
      return const Text("None",
          style: TextStyle(fontSize: 10, color: Colors.grey));
    }
    return Wrap(
      spacing: 4,
      runSpacing: 4,
      children: audiences.map<Widget>((aud) {
        final label = aud.toString();
        Color bg = Colors.blue.withValues(alpha: 0.1);
        Color text = Colors.blue;

        if (label.toLowerCase() == 'parents' ||
            label.toLowerCase() == 'parent') {
          bg = Colors.purple.withValues(alpha: 0.1);
          text = Colors.purple;
        } else if (label.toLowerCase() == 'staff' ||
            label.toLowerCase() == 'teacher' ||
            label.toLowerCase() == 'admin' ||
            label.toLowerCase() == 'super_admin') {
          bg = Colors.teal.withValues(alpha: 0.1);
          text = Colors.teal;
        } else if (label.toLowerCase() == 'public') {
          bg = Colors.amber.withValues(alpha: 0.1);
          text = Colors.amber;
        }

        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration:
              BoxDecoration(color: bg, borderRadius: BorderRadius.circular(4)),
          child: Text(
            label.toUpperCase(),
            style: TextStyle(
                color: text, fontSize: 9, fontWeight: FontWeight.bold),
          ),
        );
      }).toList(),
    );
  }

  Widget _buildPriorityBadge(String? priority) {
    final low = (priority ?? 'Medium').trim().toLowerCase();
    Color color = Colors.blue;
    String label = 'Medium';
    if (low == 'high' || low == 'urgent' || low == 'critical') {
      color = Colors.red;
      label = low == 'urgent' ? 'Urgent' : (low == 'critical' ? 'Critical' : 'High');
    } else if (low == 'medium' || low == 'normal') {
      color = Colors.orange;
      label = 'Medium';
    } else if (low == 'low') {
      color = Colors.blue;
      label = 'Low';
    } else if ((priority ?? '').trim().isNotEmpty) {
      label = priority!.trim();
    }

    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text(
          label,
          style: TextStyle(
              color: color, fontSize: 10, fontWeight: FontWeight.bold),
        ),
      ),
    );
  }

  Widget _buildStatusBadge(String? status) {
    final low = (status ?? 'Draft').trim().toLowerCase();
    Color bg = Colors.grey.withValues(alpha: 0.1);
    Color text = Colors.grey;
    String label = 'Draft';

    if (low == 'published') {
      bg = const Color(0xFF10B981).withValues(alpha: 0.1);
      text = const Color(0xFF10B981);
      label = 'Published';
    } else if (low == 'scheduled') {
      bg = const Color(0xFF8B5CF6).withValues(alpha: 0.1);
      text = const Color(0xFF8B5CF6);
      label = 'Scheduled';
    } else if (low == 'expired' || low == 'archived') {
      bg = const Color(0xFFEF4444).withValues(alpha: 0.1);
      text = const Color(0xFFEF4444);
      label = low == 'archived' ? 'Archived' : 'Expired';
    } else if ((status ?? '').trim().isNotEmpty) {
      label = status!.trim()[0].toUpperCase() + status.trim().substring(1);
    }

    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration:
            BoxDecoration(color: bg, borderRadius: BorderRadius.circular(6)),
        child: Text(
          label,
          style:
              TextStyle(color: text, fontSize: 10, fontWeight: FontWeight.bold),
        ),
      ),
    );
  }

  String _formatDate(Map<String, dynamic> ann) {
    final dateStr = ann['published_at'] ?? ann['scheduled_at'];
    if (dateStr == null) return "--";
    return DateFormatter.formatDateTime(dateStr, separator: '\n', fallback: '--');
  }

  Widget _buildPaginationFooter(bool isDark) {
    return AppPaginationBar(
      currentPage: _currentPage,
      totalItems: _totalRecords,
      pageSize: _pageSize,
      currentItemCount: _announcements.length,
      pageSizes: const [5, 10, 20, 50],
      itemLabel: 'announcements',
      showContainer: false,
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
      onPageChanged: (page) {
        setState(() => _currentPage = page);
        _fetchAnnouncements();
      },
      onPageSizeChanged: (val) {
        setState(() {
          _pageSize = val;
          _currentPage = 1;
        });
        _fetchAnnouncements();
      },
    );
  }

  Widget _buildDoughnutCard(bool isDark) {
    final breakdown =
        Map<String, dynamic>.from(_stats['audience_breakdown'] ?? {});
    final total = breakdown.values.fold(0, (sum, val) => sum + (val as int));

    List<PieChartSectionData> sections = [];
    final List<Color> colors = [
      const Color(0xFF3B82F6),
      const Color(0xFF8B5CF6),
      const Color(0xFF14B8A6),
      const Color(0xFFF59E0B)
    ];
    int colorIdx = 0;

    breakdown.forEach((key, val) {
      sections.add(
        PieChartSectionData(
          value: (val as int).toDouble(),
          title: "",
          color: colors[colorIdx % colors.length],
          radius: 18,
        ),
      );
      colorIdx++;
    });

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
            color: isDark ? Colors.white10 : const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text("Audience Overview",
              style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.bold,
                  fontFamily: 'Outfit')),
          const SizedBox(height: 20),
          SizedBox(
            height: 140,
            child: Stack(
              children: [
                PieChart(
                  PieChartData(
                    sections: sections.isEmpty
                        ? [
                            PieChartSectionData(
                                value: 1,
                                color: Colors.grey.withValues(alpha: 0.2),
                                radius: 10)
                          ]
                        : sections,
                    centerSpaceRadius: 40,
                    sectionsSpace: 3,
                  ),
                ),
                Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        "$total",
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.bold,
                          color:
                              isDark ? Colors.white : const Color(0xFF0F172A),
                          fontFamily: 'Outfit',
                        ),
                      ),
                      const Text("Total",
                          style: TextStyle(
                              fontSize: 10, color: Color(0xFF64748B))),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          ...List.generate(breakdown.keys.length, (idx) {
            final key = breakdown.keys.elementAt(idx);
            final val = breakdown[key];
            final pct =
                total > 0 ? (val / total * 100).toStringAsFixed(2) : "0.00";
            return InkWell(
              onTap: () {
                setState(() {
                  _selectedAudience = key.toUpperCase();
                  _currentPage = 1;
                });
                _fetchAnnouncements();
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: colors[idx % colors.length],
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(key,
                            style: const TextStyle(
                                fontSize: 11, fontWeight: FontWeight.w600)),
                      ],
                    ),
                    Text("$val ($pct%)",
                        style: const TextStyle(
                            fontSize: 11, color: Color(0xFF64748B))),
                  ],
                ),
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _buildRecentAnnouncements(bool isDark) {
    final recent = _recentAnnouncements;

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
            color: isDark ? Colors.white10 : const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text("Recent Announcements",
              style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.bold,
                  fontFamily: 'Outfit')),
          const SizedBox(height: 16),
          recent.isEmpty
              ? const Text("No announcements found",
                  style: TextStyle(fontSize: 11, color: Color(0xFF64748B)))
              : ListView.separated(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: recent.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 12),
                  itemBuilder: (context, idx) {
                    final ann = recent[idx];
                    return InkWell(
                      onTap: () => _openEditForm(ann),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: Theme.of(context)
                                  .colorScheme
                                  .primary
                                  .withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Icon(Icons.campaign_rounded,
                                color: Theme.of(context).colorScheme.primary,
                                size: 14),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  ann['title'] ?? "",
                                  style: const TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold),
                                  overflow: TextOverflow.ellipsis,
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  ann['published_at'] != null
                                      ? DateFormatter.formatDate(
                                          ann['published_at'],
                                          fallback: 'Draft')
                                      : "Draft",
                                  style: const TextStyle(
                                      fontSize: 9, color: Color(0xFF64748B)),
                                ),
                              ],
                            ),
                          ),
                          _buildStatusBadge(ann['status']),
                        ],
                      ),
                    );
                  },
                ),
        ],
      ),
    );
  }

  Widget _buildQuickActionsCard(bool isDark) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
            color: isDark ? Colors.white10 : const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text("Quick Actions",
              style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.bold,
                  fontFamily: 'Outfit')),
          const SizedBox(height: 12),
          _buildQuickActionTile("Announcement Templates",
              "Use pre-built templates", Icons.file_copy_outlined, isDark),
          const SizedBox(height: 8),
          _buildQuickActionTile("Audience Groups", "Manage audience lists",
              Icons.groups_outlined, isDark),
          const SizedBox(height: 8),
          _buildQuickActionTile(
              "Notification Settings",
              "Configure delivery preferences",
              Icons.notifications_none_rounded,
              isDark),
        ],
      ),
    );
  }

  Widget _buildQuickActionTile(
      String title, String desc, IconData icon, bool isDark) {
    return InkWell(
      onTap: () {
        if (title == "Announcement Templates") {
          _showTemplatesDialog();
        } else if (title == "Audience Groups") {
          _showAudienceGroupsDialog();
        } else if (title == "Notification Settings") {
          context.go(ApiService.isPlatformMode ? '/platform/notifications' : '/admin/alerts-notifications');
        }
      },
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            Icon(icon, size: 16, color: const Color(0xFF64748B)),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: const TextStyle(
                          fontSize: 11, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 2),
                  Text(desc,
                      style: const TextStyle(
                          fontSize: 9, color: Color(0xFF64748B))),
                ],
              ),
            ),
            const Icon(Icons.chevron_right_rounded,
                size: 16, color: Color(0xFF64748B)),
          ],
        ),
      ),
    );
  }

  void _showTemplatesDialog() {
    showDialog(
      context: context,
      builder: (context) {
        final isDark = Theme.of(context).brightness == Brightness.dark;
        final cardColor = isDark ? const Color(0xFF1E293B) : Colors.white;
        final textColor = isDark ? Colors.white : const Color(0xFF0F172A);
        final subtitleColor = isDark ? Colors.white60 : const Color(0xFF64748B);

        final templates = [
          {
            "title": "Sports Day Announcement",
            "description":
                "Annual sports day will be held on June 20 at main ground. Attend and support!",
            "audience": ["STUDENT", "TEACHER"],
            "priority": "Low",
            "status": "Scheduled"
          },
          {
            "title": "PTM Schedule Notice",
            "description":
                "Parent Teacher Meeting is scheduled for next Saturday from 9 AM to 1 PM.",
            "audience": ["PARENT", "ADMIN"],
            "priority": "Medium",
            "status": "Published"
          },
          {
            "title": "Holiday Notice",
            "description":
                "Institute will remain closed on upcoming Monday on account of national holiday.",
            "audience": ["STUDENT", "TEACHER", "PARENT"],
            "priority": "High",
            "status": "Scheduled"
          },
          {
            "title": "Staff Meeting Invitation",
            "description":
                "Weekly staff review meeting is scheduled on Friday at 3:00 PM in conference hall.",
            "audience": ["TEACHER"],
            "priority": "Medium",
            "status": "Draft"
          }
        ];

        return AlertDialog(
          backgroundColor: cardColor,
          insetPadding: const ResponsiveInsetPadding(),
          title: Text("Select Announcement Template",
              style: TextStyle(
                  color: textColor,
                  fontSize: 14,
                  fontWeight: FontWeight.bold,
                  fontFamily: 'Outfit')),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400),
            child: SizedBox(
              width: double.maxFinite,
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: templates.length,
                separatorBuilder: (_, __) => const Divider(),
                itemBuilder: (context, idx) {
                  final t = templates[idx];
                  return ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(t['title'] as String,
                        style: TextStyle(
                            color: textColor,
                            fontSize: 12,
                            fontWeight: FontWeight.bold)),
                    subtitle: Text(t['description'] as String,
                        style: TextStyle(color: subtitleColor, fontSize: 10),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis),
                    trailing: const Icon(Icons.arrow_forward_ios, size: 10),
                    onTap: () {
                      Navigator.of(context).pop();
                      _openCreateForm();
                      // Populate fields
                      _formControllers.title.text = t['title'] as String;
                      _formControllers.description.text =
                          t['description'] as String;
                      setState(() {
                        _formAudiences = List<String>.from(t['audience'] as List);
                        _formPriority = t['priority'] as String;
                        _formStatus = t['status'] as String;
                      });
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text("Template '${t['title']}' loaded!"),
                          backgroundColor: Theme.of(context).colorScheme.primary,
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text("Cancel", style: TextStyle(fontSize: 12)),
            ),
          ],
        );
      },
    );
  }

  void _showAudienceGroupsDialog() {
    showDialog(
      context: context,
      builder: (context) {
        final isDark = Theme.of(context).brightness == Brightness.dark;
        final cardColor = isDark ? const Color(0xFF1E293B) : Colors.white;
        final textColor = isDark ? Colors.white : const Color(0xFF0F172A);
        final subtitleColor = isDark ? Colors.white60 : const Color(0xFF64748B);

        final breakdown =
            Map<String, dynamic>.from(_stats['audience_breakdown'] ?? {});

        return AlertDialog(
          backgroundColor: cardColor,
          insetPadding: const ResponsiveInsetPadding(),
          title: Text("Audience Groups Overview",
              style: TextStyle(
                  color: textColor,
                  fontSize: 14,
                  fontWeight: FontWeight.bold,
                  fontFamily: 'Outfit')),
          content: SizedBox(
            width: 320,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
              children: [
                _buildGroupTile("Students", breakdown['Student'] ?? 0,
                    Icons.school_outlined, textColor, subtitleColor),
                const Divider(),
                _buildGroupTile("Teachers", breakdown['Teacher'] ?? 0,
                    Icons.people_outline, textColor, subtitleColor),
                const Divider(),
                _buildGroupTile("Parents", breakdown['Parent'] ?? 0,
                    Icons.family_restroom_outlined, textColor, subtitleColor),
                const Divider(),
                _buildGroupTile(
                    "Admins",
                    breakdown['Admin'] ?? 0,
                    Icons.admin_panel_settings_outlined,
                    textColor,
                    subtitleColor),
                const Divider(),
                _buildGroupTile("Directors", breakdown['Director'] ?? 0,
                    Icons.work_outline, textColor, subtitleColor),
              ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text("Close", style: TextStyle(fontSize: 12)),
            ),
          ],
        );
      },
    );
  }

  Widget _buildGroupTile(String name, int count, IconData icon, Color textColor,
      Color subtitleColor) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading:
          Icon(icon, color: Theme.of(context).colorScheme.primary, size: 16),
      title: Text(name,
          style: TextStyle(
              color: textColor, fontSize: 12, fontWeight: FontWeight.bold)),
      trailing: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Text(
          "$count Active",
          style: TextStyle(
              color: Theme.of(context).colorScheme.primary,
              fontSize: 9,
              fontWeight: FontWeight.bold),
        ),
      ),
    );
  }

  void _showConfirmDelete(String id) {
    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          insetPadding: const ResponsiveInsetPadding(),
          backgroundColor:
              isDarkTheme(context) ? const Color(0xFF1E293B) : Colors.white,
          title: const Text("Delete Announcement"),
          content: const Text(
              "Are you sure you want to permanently delete this announcement?"),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text("Cancel"),
            ),
            ElevatedButton(
              onPressed: () {
                Navigator.pop(context);
                _deleteAnnouncement(id);
              },
              style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFEF4444)),
              child:
                  const Text("Delete", style: TextStyle(color: Colors.white)),
            ),
          ],
        );
      },
    );
  }

  bool isDarkTheme(BuildContext context) {
    return Theme.of(context).brightness == Brightness.dark;
  }

  Widget _buildFormCard(ThemeData theme, bool isDark) {
    final titleLabel =
        _editingAnnouncement == null ? 'New Announcement' : 'Edit Announcement';

    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
            color: isDark ? Colors.white10 : const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                titleLabel,
                style: TextStyle(
                  color: isDark ? Colors.white : const Color(0xFF0F172A),
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  fontFamily: 'Outfit',
                ),
              ),
              IconButton(
                icon: const Icon(Icons.close_rounded),
                onPressed: () => setState(() => _isCreatingOrEditing = false),
              ),
            ],
          ),
          const SizedBox(height: 20),
          TextField(
            controller: _formControllers.title,
            decoration: _buildInputDecoration(
                "Announcement Title",
                "Enter announcement title...",
                Icons.title_rounded,
                theme,
                isDark),
            style: const TextStyle(fontSize: 12),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              const Text(
                'Markdown / Rich Text Body',
                style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
              ),
              const Spacer(),
              _mdChip('B', '**bold text**'),
              _mdChip('I', '*italic text*'),
              _mdChip('H2', '\n## Section Heading\n'),
              _mdChip('List', '\n- Bullet point\n'),
              _mdChip('Link', '[Link Text](https://shamiit.com)'),
            ],
          ),
          const SizedBox(height: 6),
          TextField(
            controller: _formControllers.description,
            maxLines: 5,
            decoration: _buildInputDecoration(
                "Description / Body (Supports Markdown)",
                "Compose announcement body...",
                Icons.description_outlined,
                theme,
                isDark),
            style: const TextStyle(fontSize: 12),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      "Audience (Select multiple)",
                      style: TextStyle(
                        color:
                            isDark ? Colors.white70 : const Color(0xFF64748B),
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        fontFamily: 'Outfit',
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children:
                          ({..._roles.map((r) => r['name'].toString()), "public"})
                              .map<Widget>((roleName) {
                        final isSelected = _formAudiences
                            .any((a) => a.toLowerCase() == roleName.toLowerCase());
                        return FilterChip(
                          label: Text(roleName.toUpperCase(),
                              style: const TextStyle(
                                  fontSize: 10, fontWeight: FontWeight.bold)),
                          selected: isSelected,
                          selectedColor: Theme.of(context)
                              .colorScheme
                              .primary
                              .withValues(alpha: 0.2),
                          checkmarkColor: Theme.of(context).colorScheme.primary,
                          onSelected: (bool selected) {
                            setState(() {
                              if (selected) {
                                if (!isSelected) _formAudiences.add(roleName);
                                if (roleName.toLowerCase() == 'public') {
                                  _formIsPublic = true;
                                }
                              } else {
                                _formAudiences.removeWhere(
                                    (a) => a.toLowerCase() == roleName.toLowerCase());
                                if (roleName.toLowerCase() == 'public') {
                                  _formIsPublic = false;
                                }
                              }
                            });
                          },
                        );
                      }).toList(),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 16),
              if (ApiService.isPlatformMode)
                Expanded(
                  child: _buildFormDropdown(
                    "Partner Org",
                    _formInstituteId ?? "All Institutions",
                    ["All Institutions"] +
                        _institutes.map((s) => s['id'].toString()).toList(),
                    (val) {
                      setState(() {
                        _formInstituteId = val == "All Institutions" ? null : val;
                      });
                    },
                    theme,
                    isDark,
                    displayMapper: (id) {
                      if (id == "All Institutions") return "All Partner Orgs";
                      final match = _institutes.firstWhere(
                          (s) => s['id'].toString() == id,
                          orElse: () => null);
                      return match != null ? match['name'].toString() : id;
                    },
                  ),
                ),
            ],
          ),
          if (ApiService.isPlatformMode) ...[
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: isDark
                    ? Colors.white.withValues(alpha: 0.03)
                    : const Color(0xFFF5F3FF),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                    color: const Color(0xFF7C3AED).withValues(alpha: 0.25)),
              ),
              child: Material(
                type: MaterialType.transparency,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                  AppGradientSwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text(
                      'Publish on Public Website (/announcements)',
                      style:
                          TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                    ),
                    subtitle: const Text(
                      'When enabled & Published, this post appears live on the SHAMIIT Public Announcements page.',
                      style: TextStyle(fontSize: 11),
                    ),
                    value: _formIsPublic,
                    onChanged: (v) {
                      setState(() {
                        _formIsPublic = v;
                        if (v) {
                          if (!_formAudiences
                              .any((a) => a.toLowerCase() == 'public')) {
                            _formAudiences.add('public');
                          }
                        } else {
                          _formAudiences.removeWhere(
                              (a) => a.toLowerCase() == 'public');
                        }
                      });
                    },
                  ),
                  if (_formIsPublic) ...[
                    const Divider(height: 18),
                    Row(
                      children: [
                        Expanded(
                          child: _buildFormDropdown(
                            "Public Category",
                            _formCategory,
                            {..._categoryOptions, _formCategory}.toList(),
                            (val) {
                              if (val != null) {
                                setState(() => _formCategory = val);
                              }
                            },
                            theme,
                            isDark,
                            displayMapper: (c) =>
                                _categoryLabels[c] ??
                                c.replaceAll('_', ' ').toUpperCase(),
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: TextField(
                            controller: _formControllers.slug,
                            decoration: _buildInputDecoration(
                                "URL Slug (optional)",
                                "auto-generated-from-title",
                                Icons.link_rounded,
                                theme,
                                isDark),
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Products & Business Divisions',
                      style: TextStyle(
                        color:
                            isDark ? Colors.white70 : const Color(0xFF64748B),
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        fontFamily: 'Outfit',
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: _divisionOptions.map((divCode) {
                        final selected = _formDivisions.contains(divCode);
                        return FilterChip(
                          label: Text(
                            _divisionLabels[divCode] ?? divCode.toUpperCase(),
                            style: const TextStyle(
                                fontSize: 10.5, fontWeight: FontWeight.w600),
                          ),
                          selected: selected,
                          onSelected: (v) {
                            setState(() {
                              if (v) {
                                if (!selected) _formDivisions.add(divCode);
                              } else if (_formDivisions.length > 1) {
                                _formDivisions.remove(divCode);
                              }
                            });
                          },
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _formControllers.summary,
                      maxLines: 2,
                      decoration: _buildInputDecoration(
                          "Short Public Summary / Excerpt",
                          "Concise 1-2 line card summary shown in the announcements list...",
                          Icons.short_text_rounded,
                          theme,
                          isDark),
                      style: const TextStyle(fontSize: 12),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _formControllers.coverImageUrl,
                            decoration: _buildInputDecoration(
                                "Cover Image URL / Asset (optional)",
                                "assets/images/ann_thumb_notice_3d.jpg or https://...",
                                Icons.image_outlined,
                                theme,
                                isDark),
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                        const SizedBox(width: 8),
                        OutlinedButton.icon(
                          onPressed: _isUploadingMedia
                              ? null
                              : () => _pickAndUploadMedia(purpose: 'image'),
                          icon: const Icon(Icons.upload_rounded, size: 15),
                          label: Text(_isUploadingMedia ? 'Uploading...' : 'Upload',
                              style: const TextStyle(fontSize: 11.5)),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _formControllers.videoUrl,
                      decoration: _buildInputDecoration(
                          "Video Briefing URL (YouTube / MP4 link, optional)",
                          "https://www.youtube.com/watch?v=...",
                          Icons.play_circle_outline_rounded,
                          theme,
                          isDark),
                      style: const TextStyle(fontSize: 12),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        const Text(
                          'Downloadable Attachments / Press Kit',
                          style: TextStyle(
                              fontSize: 11.5, fontWeight: FontWeight.w700),
                        ),
                        const Spacer(),
                        TextButton.icon(
                          onPressed: _isUploadingMedia
                              ? null
                              : () =>
                                  _pickAndUploadMedia(purpose: 'attachment'),
                          icon: const Icon(Icons.attach_file_rounded, size: 15),
                          label: const Text('+ Upload File',
                              style: TextStyle(fontSize: 11.5)),
                        ),
                      ],
                    ),
                    if (_formAttachments.isNotEmpty)
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children:
                            _formAttachments.asMap().entries.map((entry) {
                          return InputChip(
                            label: Text('${entry.value['name'] ?? 'File'}',
                                style: const TextStyle(fontSize: 11)),
                            onDeleted: () => setState(
                                () => _formAttachments.removeAt(entry.key)),
                          );
                        }).toList(),
                      ),
                    const SizedBox(height: 12),
                    ExpansionTile(
                      tilePadding: EdgeInsets.zero,
                      title: const Text(
                        'SEO Metadata (Title, Description & Keywords)',
                        style: TextStyle(
                            fontSize: 12, fontWeight: FontWeight.w700),
                      ),
                      children: [
                        TextField(
                          controller: _formControllers.seoTitle,
                          decoration: _buildInputDecoration(
                              "SEO Meta Title (optional)",
                              "Custom browser/search title...",
                              Icons.manage_search_rounded,
                              theme,
                              isDark),
                          style: const TextStyle(fontSize: 12),
                        ),
                        const SizedBox(height: 10),
                        TextField(
                          controller: _formControllers.seoDescription,
                          maxLines: 2,
                          decoration: _buildInputDecoration(
                              "SEO Meta Description (optional)",
                              "140-160 character summary for Google & social previews...",
                              Icons.description_outlined,
                              theme,
                              isDark),
                          style: const TextStyle(fontSize: 12),
                        ),
                        const SizedBox(height: 10),
                        TextField(
                          controller: _formControllers.seoKeywords,
                          decoration: _buildInputDecoration(
                              "SEO Keywords (comma-separated, optional)",
                              "shamiit, edushamiit, announcement",
                              Icons.tag_rounded,
                              theme,
                              isDark),
                          style: const TextStyle(fontSize: 12),
                        ),
                        const SizedBox(height: 8),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _formControllers.ctaLabel,
                            decoration: _buildInputDecoration(
                                "CTA Button Label (optional)",
                                "e.g. Explore Release Notes",
                                Icons.smart_button_rounded,
                                theme,
                                isDark),
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: TextField(
                            controller: _formControllers.ctaUrl,
                            decoration: _buildInputDecoration(
                                "CTA Target Route / URL",
                                "e.g. /products or https://...",
                                Icons.open_in_new_rounded,
                                theme,
                                isDark),
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    AppGradientSwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text(
                        'Feature in "Featured Announcements" Hero Carousel',
                        style: TextStyle(
                            fontSize: 12.5, fontWeight: FontWeight.w600),
                      ),
                      value: _formIsFeatured,
                      onChanged: (v) => setState(() => _formIsFeatured = v),
                    ),
                    AppGradientSwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text(
                        'Pin to Top of Public Announcements',
                        style: TextStyle(
                            fontSize: 12.5, fontWeight: FontWeight.w600),
                      ),
                      value: _formIsPinned,
                      onChanged: (v) => setState(() => _formIsPinned = v),
                    ),
                    AppGradientSwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text(
                        'Send Email Notification to Subscribed Users When Published',
                        style: TextStyle(
                            fontSize: 12.5, fontWeight: FontWeight.w600),
                      ),
                      subtitle: const Text(
                        'Deduplicated per subscriber so users never receive duplicate alerts for the same notice.',
                        style: TextStyle(fontSize: 11),
                      ),
                      value: _formNotifySubscribers,
                      onChanged: (v) =>
                          setState(() => _formNotifySubscribers = v),
                    ),
                  ],
                ],
                ),
              ),
            ),
          ],
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: _buildFormDropdown(
                  "Priority",
                  _formPriority,
                  {..._priorityOptions, _formPriority}.toList(),
                  (val) {
                    if (val != null) setState(() => _formPriority = val);
                  },
                  theme,
                  isDark,
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: _buildFormDropdown(
                  "Status",
                  _formStatus,
                  {..._statusOptions, _formStatus}.toList(),
                  (val) {
                    if (val != null) setState(() => _formStatus = val);
                  },
                  theme,
                  isDark,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: InkWell(
                  onTap: () => _pickDateTime(context, true),
                  child: IgnorePointer(
                    child: TextField(
                      controller: _formControllers.scheduledAt,
                      decoration: _buildInputDecoration(
                          "Scheduled Publish Time",
                          "Pick publish time...",
                          Icons.calendar_today_rounded,
                          theme,
                          isDark),
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: InkWell(
                  onTap: () => _pickDateTime(context, false),
                  child: IgnorePointer(
                    child: TextField(
                      controller: _formControllers.expiresAt,
                      decoration: _buildInputDecoration(
                          "Expiry Date & Time",
                          "Pick expiry time...",
                          Icons.event_busy_rounded,
                          theme,
                          isDark),
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              OutlinedButton(
                onPressed: () => setState(() => _isCreatingOrEditing = false),
                style: OutlinedButton.styleFrom(
                  side: BorderSide(
                      color: isDark ? Colors.white24 : const Color(0xFFCBD5E1)),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8)),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                ),
                child: Text('Cancel',
                    style: TextStyle(
                        color:
                            isDark ? Colors.white70 : const Color(0xFF64748B),
                        fontSize: 12,
                        fontWeight: FontWeight.bold)),
              ),
              const SizedBox(width: 12),
              ElevatedButton(
                onPressed: _isActionLoading ? null : _saveAnnouncement,
                style: ElevatedButton.styleFrom(
                  backgroundColor: Theme.of(context).colorScheme.primary,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8)),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                ),
                child: _isActionLoading
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: Colors.white))
                    : const Text('Save',
                        style: TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.bold)),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _mdChip(String label, String snippet) {
    return Padding(
      padding: const EdgeInsets.only(left: 4),
      child: InkWell(
        borderRadius: BorderRadius.circular(6),
        onTap: () {
          final t = _formControllers.description.text;
          final sep = t.isEmpty || t.endsWith(' ') || t.endsWith('\n') ? '' : ' ';
          _formControllers.description.text = '$t$sep$snippet';
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
          decoration: BoxDecoration(
            color: const Color(0xFFEDE9FE),
            borderRadius: BorderRadius.circular(6),
          ),
          child: Text(
            label,
            style: const TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w800,
              color: Color(0xFF5B21B6),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _pickAndUploadMedia({required String purpose}) async {
    try {
      final res = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: purpose == 'image'
            ? const ['jpg', 'jpeg', 'png', 'webp', 'gif']
            : const ['pdf', 'doc', 'docx', 'txt', 'jpg', 'jpeg', 'png', 'webp'],
        withData: true,
      );
      if (res == null || res.files.isEmpty) return;
      final file = res.files.first;
      final bytes = file.bytes;
      if (bytes == null || bytes.isEmpty) return;
      setState(() => _isUploadingMedia = true);
      final up = await ApiService().multipartPostBytes(
        '/platform/website/media/upload?purpose=$purpose',
        bytes,
        file.name,
        'file',
      );
      final data = Map<String, dynamic>.from(up['data'] as Map? ?? {});
      final url = '${data['url'] ?? ''}'.trim();
      if (!mounted) return;
      if (url.isNotEmpty) {
        setState(() {
          if (purpose == 'image') {
            _formControllers.coverImageUrl.text = url;
          } else {
            _formAttachments.add({
              'name': file.name,
              'url': url,
              'size': file.size,
            });
          }
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Uploaded ${file.name}'),
            backgroundColor: const Color(0xFF10B981),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text('Upload failed: $e'),
              backgroundColor: Colors.redAccent),
        );
      }
    } finally {
      if (mounted) setState(() => _isUploadingMedia = false);
    }
  }

  Widget _buildFormDropdown(
    String label,
    String value,
    List<String> items,
    void Function(String?) onChanged,
    ThemeData theme,
    bool isDark, {
    String Function(String)? displayMapper,
  }) {
    final activeValue =
        items.contains(value) ? value : (items.isNotEmpty ? items.first : null);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            color: isDark ? Colors.white70 : const Color(0xFF64748B),
            fontSize: 11,
            fontWeight: FontWeight.bold,
            fontFamily: 'Outfit',
          ),
        ),
        const SizedBox(height: 6),
        Container(
          width: double.infinity,
          height: 38,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: isDark
                ? Colors.white.withValues(alpha: 0.02)
                : const Color(0xFFF8FAFC),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
                color: isDark ? Colors.white10 : const Color(0xFFCBD5E1)),
          ),
          child: DropdownButtonHideUnderline(
            child: AppSearchableDropdown<String>.fromMenuItems(
              value: activeValue,
              isExpanded: true,
              dropdownColor: isDark ? const Color(0xFF1E293B) : Colors.white,
              style: TextStyle(
                  color: isDark ? Colors.white : const Color(0xFF0F172A),
                  fontSize: 12),
              onChanged: onChanged,
              items: items.map((String item) {
                return DropdownMenuItem<String>(
                  value: item,
                  child: Text(
                      displayMapper != null ? displayMapper(item) : item,
                      style: const TextStyle(fontSize: 12)),
                );
              }).toList(),
            ),
          ),
        ),
      ],
    );
  }

  InputDecoration _buildInputDecoration(
      String label, String hint, IconData icon, ThemeData theme, bool isDark) {
    return InputDecoration(
      labelText: label,
      hintText: hint,
      prefixIcon: Icon(icon, color: const Color(0xFF64748B), size: 16),
      labelStyle: const TextStyle(
          color: Color(0xFF64748B), fontSize: 11, fontWeight: FontWeight.bold),
      hintStyle: const TextStyle(color: Color(0xFF94A3B8), fontSize: 11),
      floatingLabelBehavior: FloatingLabelBehavior.always,
      filled: true,
      fillColor: isDark
          ? Colors.white.withValues(alpha: 0.02)
          : const Color(0xFFF8FAFC),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: BorderSide(
            color: isDark ? Colors.white10 : const Color(0xFFCBD5E1)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: BorderSide(
            color: Theme.of(context).colorScheme.primary, width: 1.5),
      ),
    );
  }

  Future<void> _triggerManualEmailBlast(Map<String, dynamic> ann) async {
    final alreadySent = (ann['email_sent_count'] as num?)?.toInt() ?? 0;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Send Subscriber Email Blast'),
        content: Text(
          alreadySent > 0
              ? 'Emails were previously sent ($alreadySent recipient(s)). Do you want to send again to any unsent or all active subscribers?'
              : 'Broadcast "${ann['title']}" via email to all active SHAMIIT public announcement subscribers?',
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          ElevatedButton.icon(
            onPressed: () => Navigator.pop(ctx, true),
            icon: const Icon(Icons.send_rounded, size: 15),
            label: Text(alreadySent > 0 ? 'Resend Blast' : 'Send Email Blast'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _isActionLoading = true);
    try {
      final res = await ApiService().post(
        '/admin/announcements/${ann['id']}/notify-subscribers',
        {'force_resend': alreadySent > 0},
      );
      final d = Map<String, dynamic>.from(res['data'] as Map? ?? {});
      if (!mounted) return;
      _refreshData();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
              'Email blast completed: ${d['sent'] ?? 0} sent, ${d['failed'] ?? 0} failed.'),
          backgroundColor: const Color(0xFF10B981),
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text('Email blast failed: $e'),
              backgroundColor: Colors.redAccent),
        );
      }
    } finally {
      if (mounted) setState(() => _isActionLoading = false);
    }
  }

  Future<void> _showDeliveryLogDialog(Map<String, dynamic> ann) async {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        insetPadding: const ResponsiveInsetPadding(),
        title: Text(
          'Email Delivery Log • ${ann['title'] ?? ''}',
          style: const TextStyle(
              fontFamily: 'Outfit', fontWeight: FontWeight.bold, fontSize: 15),
        ),
        content: SizedBox(
          width: 520,
          height: 360,
          child: FutureBuilder<dynamic>(
            future: ApiService().get(
                '/admin/announcements/${ann['id']}/deliveries',
                useCache: false),
            builder: (ctx, snap) {
              if (snap.connectionState == ConnectionState.waiting) {
                return const Center(child: CircularProgressIndicator());
              }
              if (snap.hasError) {
                return Center(
                    child: Text('Failed to load delivery log: ${snap.error}'));
              }
              final raw = snap.data;
              final rawData = raw is Map ? raw['data'] : raw;
              final List<Map<dynamic, dynamic>> items;
              if (rawData is List) {
                items = rawData.whereType<Map>().toList();
              } else if (rawData is Map) {
                items = ((rawData['items'] ?? rawData['deliveries']) as List? ?? [])
                    .whereType<Map>()
                    .toList();
              } else if (raw is Map && raw['items'] is List) {
                items = (raw['items'] as List).whereType<Map>().toList();
              } else {
                items = const [];
              }
              if (items.isEmpty) {
                return const Center(
                  child: Text(
                    'No emails have been sent for this announcement yet.\nUse the envelope button to broadcast to subscribers.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Color(0xFF64748B), fontSize: 12.5),
                  ),
                );
              }
              return ListView.separated(
                itemCount: items.length,
                separatorBuilder: (_, __) => const Divider(height: 1),
                itemBuilder: (_, i) {
                  final row = items[i];
                  final st = '${row['status'] ?? 'sent'}'.toLowerCase();
                  final ok = st == 'sent';
                  return ListTile(
                    dense: true,
                    leading: Icon(
                      ok
                          ? Icons.check_circle_outline_rounded
                          : Icons.error_outline_rounded,
                      color: ok ? const Color(0xFF10B981) : Colors.redAccent,
                      size: 18,
                    ),
                    title: Text('${row['recipient_email'] ?? ''}',
                        style: const TextStyle(
                            fontWeight: FontWeight.w600, fontSize: 12)),
                    subtitle: Text(
                      row['error_message'] != null &&
                              '${row['error_message']}'.isNotEmpty
                          ? '${row['error_message']}'
                          : DateFormatter.formatDateTime(row['sent_at'],
                              fallback: '--'),
                      style: const TextStyle(fontSize: 11),
                    ),
                    trailing: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 7, vertical: 2),
                      decoration: BoxDecoration(
                        color: (ok ? const Color(0xFF10B981) : Colors.redAccent)
                            .withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(5),
                      ),
                      child: Text(
                        st.toUpperCase(),
                        style: TextStyle(
                          fontSize: 9.5,
                          fontWeight: FontWeight.bold,
                          color:
                              ok ? const Color(0xFF10B981) : Colors.redAccent,
                        ),
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
        ],
      ),
    );
  }
}
