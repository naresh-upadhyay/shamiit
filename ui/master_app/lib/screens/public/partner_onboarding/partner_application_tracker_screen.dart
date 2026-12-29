import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../public_website_provider.dart';
import 'partner_onboarding_shell.dart';
import 'partner_onboarding_state.dart';

const Set<String> _kIncompleteDraftStatuses = {
  'DRAFT',
  'EMAIL_VERIFICATION_PENDING',
  'PHONE_VERIFICATION_PENDING',
  'KYC_PENDING',
  'KYC_DOCUMENTS_REQUIRED',
  'FINANCIAL_DETAILS_PENDING',
  'ZONE_SELECTION_PENDING',
  'PLAN_SELECTION_PENDING',
  'PAYMENT_PENDING',
};

bool _isDraftIncomplete(
  Map<String, dynamic> app,
  Map<String, dynamic>? progress,
) {
  final status = '${app['status'] ?? ''}'.toUpperCase();
  if (status == 'ACTIVE' || status == 'CANCELLED' || status == 'SUSPENDED') {
    return false;
  }
  if (progress != null && progress.containsKey('is_incomplete')) {
    return progress['is_incomplete'] == true;
  }
  return _kIncompleteDraftStatuses.contains(status);
}

String _stepRouteForNumber(int step) {
  switch (step) {
    case 1:
      return '/partner/onboarding/personal-details';
    case 2:
      return '/partner/onboarding/financial-details';
    case 3:
      return '/partner/onboarding/zone-selection';
    case 4:
      return '/partner/onboarding/payment';
    default:
      return '/partner/onboarding/personal-details';
  }
}

class PartnerApplicationTrackerScreen extends ConsumerStatefulWidget {
  const PartnerApplicationTrackerScreen({
    super.key,
    this.initialRef,
    this.initialTracking,
  });

  final String? initialRef;
  final Map<String, dynamic>? initialTracking;

  @override
  ConsumerState<PartnerApplicationTrackerScreen> createState() =>
      _PartnerApplicationTrackerScreenState();
}

class _PartnerApplicationTrackerScreenState
    extends ConsumerState<PartnerApplicationTrackerScreen> {
  final _lookupCtrl = TextEditingController();
  Map<String, dynamic>? _tracking;
  bool _loading = false;
  bool _uploadingDoc = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _tracking = widget.initialTracking;
    if (widget.initialRef != null && widget.initialRef!.trim().isNotEmpty) {
      _lookupCtrl.text = widget.initialRef!.trim();
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (widget.initialTracking == null) {
        _initLookup();
      }
    });
  }

  @override
  void didUpdateWidget(covariant PartnerApplicationTrackerScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialTracking != oldWidget.initialTracking) {
      setState(() => _tracking = widget.initialTracking);
    }
    if (widget.initialRef != oldWidget.initialRef &&
        widget.initialRef != null &&
        widget.initialRef!.trim().isNotEmpty) {
      _lookupCtrl.text = widget.initialRef!.trim();
      if (widget.initialTracking == null) {
        _lookup(widget.initialRef);
      }
    }
  }

  @override
  void dispose() {
    _lookupCtrl.dispose();
    super.dispose();
  }

  Future<void> _initLookup() async {
    final sess = PartnerOnboardingSession.instance;
    await sess.ensureLoaded();
    final ref = widget.initialRef?.trim().isNotEmpty == true
        ? widget.initialRef!.trim()
        : (sess.loanReference ?? sess.applicationCode ?? '');
    if (ref.isNotEmpty) {
      _lookupCtrl.text = ref;
      await _lookup(ref);
    } else if (mounted) {
      setState(() {});
    }
  }

  Future<void> _lookup([String? explicit]) async {
    final ref = (explicit ?? _lookupCtrl.text).trim();
    if (ref.isEmpty) {
      setState(() {
        _error = 'Enter your Application ID (ESH-PART-...) or Loan Reference.';
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await PartnerOnboardingSession.instance.fetchTrackingStatus(
        ref,
      );
      if (!mounted) return;
      setState(() {
        _loading = false;
        if (res['application'] != null) {
          _tracking = res;
        } else {
          _tracking = null;
          _error = 'No partner application matched "$ref".';
        }
      });
    } catch (e) {
      if (!mounted) return;
      final msg = e.toString().replaceFirst(RegExp(r'^Exception:\s*'), '').trim();
      setState(() {
        _loading = false;
        _tracking = null;
        _error = msg.isNotEmpty ? msg : 'No partner application matched "$ref".';
      });
    }
  }

  Future<void> _uploadRequestedDoc(String reqLabel) async {
    final picked = await FilePicker.platform.pickFiles(withData: true);
    if (picked == null || picked.files.isEmpty || !mounted) return;
    final file = picked.files.first;
    final bytes = file.bytes;
    if (bytes == null) return;
    setState(() => _uploadingDoc = true);
    String? err;
    try {
      await PartnerOnboardingSession.instance.uploadDocument(
        docType: 'ADDITIONAL_SUPPORTING',
        bytes: bytes,
        filename: file.name,
        docLabel: reqLabel,
      );
    } catch (e) {
      err = e.toString();
    }
    if (!mounted) return;
    setState(() => _uploadingDoc = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          err ?? 'Uploaded ${file.name} for reviewer.',
        ),
        backgroundColor:
            err == null ? const Color(0xFF059669) : const Color(0xFFDC2626),
      ),
    );
    if (err == null) {
      await _lookup(_lookupCtrl.text);
    }
  }

  Future<void> _launchUri(String uriStr) async {
    final uri = Uri.tryParse(uriStr);
    if (uri != null && await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  Future<void> _resumeToStep(
    Map<String, dynamic> app,
    String targetRoute,
  ) async {
    final sess = PartnerOnboardingSession.instance;
    final appId = (app['id'] ?? '').toString();
    final lookupRef = _lookupCtrl.text.trim().isNotEmpty
        ? _lookupCtrl.text.trim()
        : (app['application_code'] ?? '').toString();

    if (appId.isNotEmpty &&
        sess.applicationId == appId &&
        (sess.resumeToken ?? '').isNotEmpty) {
      await sess.reloadDraft();
      if (mounted) context.go(targetRoute);
      return;
    }

    if (lookupRef.isEmpty || !mounted) return;
    await _showResumeOtpDialog(
      lookupRef: lookupRef,
      maskedEmail: (app['email'] ?? '').toString(),
      targetRoute: targetRoute,
    );
  }

  Future<void> _showResumeOtpDialog({
    required String lookupRef,
    required String maskedEmail,
    required String targetRoute,
  }) async {
    final resumed = await showDialog<bool>(
      context: context,
      builder: (_) => _TrackerResumeOtpDialog(
        lookupRef: lookupRef,
        initialMaskedEmail: maskedEmail,
      ),
    );
    if (resumed == true && mounted) {
      context.go(targetRoute);
    }
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.of(context).size.width;
    final isMobile = width < 700;
    final sess = PartnerOnboardingSession.instance;
    final siteData = ref.watch(publicWebsiteProvider);
    final support = ((_tracking?['support'] as Map?) ??
                (sess.programData['support'] as Map?))
            ?.cast<String, dynamic>() ??
        const <String, dynamic>{};

    bool isLegacyPlaceholderPhone(String v) {
      final t = v.trim();
      return t.isEmpty || t == '+91 98765 43210' || t == '9876543210';
    }

    bool isLegacyPlaceholderEmail(String v) {
      final t = v.trim().toLowerCase();
      return t.isEmpty ||
          t == 'partners@edushamiit.com' ||
          t == 'partners@shamiit.com';
    }

    final rawTrackPhone = '${support['phone'] ?? ''}'.trim();
    final rawTrackEmail = '${support['email'] ?? ''}'.trim();
    final supportPhone = siteData.loaded
        ? siteData.contactPhone
        : (!isLegacyPlaceholderPhone(rawTrackPhone)
            ? rawTrackPhone
            : siteData.contactPhone);
    final supportEmail = siteData.loaded
        ? siteData.contactEmail
        : (!isLegacyPlaceholderEmail(rawTrackEmail)
            ? rawTrackEmail
            : siteData.contactEmail);
    final supportWhatsappHref = siteData.loaded
        ? siteData.whatsappHref
        : ('${support['whatsapp_href'] ?? ''}'.trim().isNotEmpty
            ? '${support['whatsapp_href']}'.trim()
            : siteData.whatsappHref);
    final loanSla =
        (_tracking?['estimated_sla']?.toString().trim().isNotEmpty == true
            ? _tracking!['estimated_sla'].toString().trim()
            : (support['loan_sla']?.toString().trim().isNotEmpty == true
                ? support['loan_sla'].toString().trim()
                : '2 - 5 business days'));

    final app = _tracking?['application'] as Map<String, dynamic>?;
    final progress = (_tracking?['progress'] as Map?)?.cast<String, dynamic>();
    final loan = _tracking?['loan'] as Map<String, dynamic>?;
    final rawUpdates = _tracking?['recent_updates'] ?? _tracking?['timeline'];
    final timeline = (rawUpdates as List? ?? const [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    final isIncomplete = app != null && _isDraftIncomplete(app, progress);
    final nextStepNum =
        int.tryParse('${progress?['first_incomplete_step'] ?? ''}') ??
            int.tryParse('${app?['current_step'] ?? '1'}') ??
            1;
    final resumeRoute = (progress?['resume_route']?.toString().trim().isNotEmpty == true)
        ? progress!['resume_route'].toString().trim()
        : _stepRouteForNumber(nextStepNum);

    return PartnerOnboardingShell(
      currentStep: 0,
      showStepBar: false,
      isTrackerSidebar: true,
      activeNav: 'resources',
      pageTitlePrefix: 'EduSHAMIIT ERP ',
      pageTitleGradient: 'Partner Program',
      pageSubtitle:
          'Track your onboarding, loan and activation status in real time.',
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: const Color(0xFFE5E0FA)),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF0B0F2E).withValues(alpha: 0.24),
              blurRadius: 34,
              offset: const Offset(0, 18),
            ),
          ],
        ),
        padding: EdgeInsets.all(isMobile ? 16 : 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _TrackerHeaderBar(
              controller: _lookupCtrl,
              loading: _loading,
              isMobile: isMobile,
              onSearch: () => _lookup(),
            ),
            if (sess.staleDraftCleared && _tracking == null) ...[
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFFBEB),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFFDE68A)),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.info_outline_rounded,
                      color: Color(0xFFD97706),
                      size: 18,
                    ),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Text(
                        'Your previous browser draft was cleared because it expired or was already finalized. Enter your Application ID to resume via OTP or start a fresh application.',
                        style: TextStyle(
                          color: Color(0xFF92400E),
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Dismiss',
                      visualDensity: VisualDensity.compact,
                      onPressed: () =>
                          setState(() => sess.staleDraftCleared = false),
                      icon: const Icon(Icons.close_rounded,
                          size: 16, color: Color(0xFF92400E)),
                    ),
                  ],
                ),
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFFFEF2F2),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFFECACA)),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.error_outline_rounded,
                      color: Color(0xFFDC2626),
                      size: 18,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        _error!,
                        style: const TextStyle(
                          color: Color(0xFF991B1B),
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (_loading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 56),
                child: Center(
                  child: CircularProgressIndicator(color: Color(0xFF7C3AED)),
                ),
              )
            else if (app == null) ...[
              const SizedBox(height: 18),
              _EmptyLookupState(
                supportPhone: supportPhone,
                supportEmail: supportEmail,
                onLaunchUri: _launchUri,
                onTrySampleHint: null,
              ),
            ] else ...[
              const SizedBox(height: 18),
              _MetadataSummaryStrip(
                app: app,
                loan: loan,
                isIncomplete: isIncomplete,
                isMobile: isMobile,
                onCopyRef: (refText) {
                  Clipboard.setData(ClipboardData(text: refText));
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Application ID copied to clipboard'),
                    ),
                  );
                },
              ),
              if (isIncomplete) ...[
                const SizedBox(height: 16),
                _IncompleteOnboardingResumeCard(
                  app: app,
                  progress: progress,
                  isMobile: isMobile,
                  primaryStep: nextStepNum.clamp(1, 4),
                  primaryRoute: resumeRoute,
                  onResumeStep: (route) => _resumeToStep(app, route),
                ),
              ],
              const SizedBox(height: 16),
              _TrackerPipelineCard(
                status: '${app['status'] ?? 'DRAFT'}',
                isIncomplete: isIncomplete,
                isLoanFlow: '${app['funding_type'] ?? ''}'.toUpperCase() == 'LOAN',
                isCompact: isMobile,
              ),
              const SizedBox(height: 16),
              LayoutBuilder(
                builder: (context, constraints) {
                  final stackColumns = constraints.maxWidth < 860;
                  final detailsCol = _ApplicationDetailsCard(
                    app: app,
                    uploadingDoc: _uploadingDoc,
                    onDownloadSummary: () {
                      final ref = _lookupCtrl.text.trim().isNotEmpty
                          ? _lookupCtrl.text.trim()
                          : (loan?['loan_reference']?.toString() ??
                              app['application_code']?.toString() ??
                              '');
                      if (ref.isNotEmpty) {
                        _launchUri(
                          PartnerOnboardingSession.instance
                              .trackingSummaryDownloadUrl(ref),
                        );
                      }
                    },
                    onUploadRequestedDoc: _uploadRequestedDoc,
                  );
                  final updatesCol = _RecentUpdatesColumn(
                    app: app,
                    timeline: timeline,
                    reviewSla: loanSla,
                  );
                  final statusAndHelpCol = _StatusAndHelpColumn(
                    status: '${app['status'] ?? 'DRAFT'}',
                    isIncomplete: isIncomplete,
                    primaryStep: nextStepNum.clamp(1, 4),
                    onContinueRegistration: () => _resumeToStep(app, resumeRoute),
                    isLoanFlow:
                        '${app['funding_type'] ?? ''}'.toUpperCase() == 'LOAN',
                    supportPhone: supportPhone,
                    supportEmail: supportEmail,
                    supportWhatsappHref: supportWhatsappHref,
                    onLaunchUri: _launchUri,
                  );

                  if (stackColumns) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        detailsCol,
                        const SizedBox(height: 14),
                        updatesCol,
                        const SizedBox(height: 14),
                        statusAndHelpCol,
                      ],
                    );
                  }
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(flex: 10, child: detailsCol),
                      const SizedBox(width: 14),
                      Expanded(flex: 11, child: updatesCol),
                      const SizedBox(width: 14),
                      Expanded(flex: 8, child: statusAndHelpCol),
                    ],
                  );
                },
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _TrackerHeaderBar extends StatelessWidget {
  const _TrackerHeaderBar({
    required this.controller,
    required this.loading,
    required this.isMobile,
    required this.onSearch,
  });

  final TextEditingController controller;
  final bool loading;
  final bool isMobile;
  final VoidCallback onSearch;

  @override
  Widget build(BuildContext context) {
    final titleRow = Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            gradient: const LinearGradient(
              colors: [Color(0xFF9333EA), Color(0xFF6366F1)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF7C3AED).withValues(alpha: 0.28),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: const Icon(
            Icons.manage_search_rounded,
            color: Colors.white,
            size: 24,
          ),
        ),
        const SizedBox(width: 14),
        const Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Track Application Status',
                style: TextStyle(
                  color: Color(0xFF111827),
                  fontSize: 21,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.3,
                ),
              ),
              SizedBox(height: 2),
              Text(
                'View the current status and progress of your EduSHAMIIT ERP partner application.',
                style: TextStyle(
                  color: Color(0xFF4B5563),
                  fontSize: 13,
                  height: 1.35,
                ),
              ),
            ],
          ),
        ),
      ],
    );

    final searchBox = Row(
      children: [
        Expanded(
          child: SizedBox(
            height: 40,
            child: TextField(
              controller: controller,
              onSubmitted: (_) => onSearch(),
              style: const TextStyle(
                color: Color(0xFF111827),
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
              decoration: InputDecoration(
                hintText: 'LOAN-ESH-... or ESH-PART-...',
                hintStyle: const TextStyle(
                  color: Color(0xFF9CA3AF),
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                ),
                prefixIcon: const Icon(
                  Icons.search_rounded,
                  size: 18,
                  color: Color(0xFF7C3AED),
                ),
                filled: true,
                fillColor: const Color(0xFFF9F8FF),
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: const BorderSide(color: Color(0xFFDCD8F0)),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: const BorderSide(
                    color: Color(0xFF7C3AED),
                    width: 1.4,
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        SizedBox(
          height: 40,
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              gradient: const LinearGradient(
                colors: [Color(0xFF7C3AED), Color(0xFF3B82F6)],
              ),
            ),
            child: ElevatedButton(
              onPressed: loading ? null : onSearch,
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.transparent,
                shadowColor: Colors.transparent,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              child: Text(
                loading ? 'Checking...' : 'Track',
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ),
      ],
    );

    if (isMobile) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          titleRow,
          const SizedBox(height: 14),
          searchBox,
        ],
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 760) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              titleRow,
              const SizedBox(height: 14),
              searchBox,
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(child: titleRow),
            const SizedBox(width: 18),
            SizedBox(width: 340, child: searchBox),
          ],
        );
      },
    );
  }
}

class _MetadataSummaryStrip extends StatelessWidget {
  const _MetadataSummaryStrip({
    required this.app,
    required this.loan,
    required this.isIncomplete,
    required this.isMobile,
    required this.onCopyRef,
  });

  final Map<String, dynamic> app;
  final Map<String, dynamic>? loan;
  final bool isIncomplete;
  final bool isMobile;
  final ValueChanged<String> onCopyRef;

  @override
  Widget build(BuildContext context) {
    final displayRef = loan?['loan_reference']?.toString().trim().isNotEmpty ==
            true
        ? loan!['loan_reference'].toString().trim()
        : (app['application_code']?.toString() ?? 'N/A');
    final status = '${app['status'] ?? 'DRAFT'}'.toUpperCase();
    final hasSubmittedAt =
        '${app['submitted_at'] ?? ''}'.trim().isNotEmpty;
    final submitted = _formatTrackerDateTime(
      hasSubmittedAt ? app['submitted_at'] : app['created_at'],
    );
    final updated = _formatTrackerDateTime(
      app['updated_at'] ?? app['submitted_at'] ?? app['created_at'],
    );

    final idCell = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Application ID',
          style: TextStyle(
            color: Color(0xFF6B7280),
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 5),
        Row(
          children: [
            Flexible(
              child: Text(
                displayRef,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Color(0xFF6D28D9),
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.2,
                ),
              ),
            ),
            const SizedBox(width: 6),
            InkWell(
              onTap: () => onCopyRef(displayRef),
              borderRadius: BorderRadius.circular(6),
              child: const Padding(
                padding: EdgeInsets.all(4),
                child: Icon(
                  Icons.copy_rounded,
                  size: 16,
                  color: Color(0xFF6D28D9),
                ),
              ),
            ),
          ],
        ),
      ],
    );

    final statusCell = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Current Status',
          style: TextStyle(
            color: Color(0xFF6B7280),
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 5),
        _StatusPillBadge(status: status),
      ],
    );

    final submittedCell = _DateMetaCell(
      label: hasSubmittedAt ? 'Submitted On' : 'Draft Created On',
      value: submitted,
    );
    final updatedCell = _DateMetaCell(
      label: 'Last Updated',
      value: updated,
    );

    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFFFCFBFF),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE3DEFA)),
      ),
      padding: EdgeInsets.symmetric(
        horizontal: isMobile ? 14 : 18,
        vertical: 14,
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth < 680) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                idCell,
                const Divider(height: 20, color: Color(0xFFEAE6FA)),
                statusCell,
                const Divider(height: 20, color: Color(0xFFEAE6FA)),
                submittedCell,
                const Divider(height: 20, color: Color(0xFFEAE6FA)),
                updatedCell,
              ],
            );
          }
          return IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(flex: 11, child: idCell),
                const VerticalDivider(width: 20, color: Color(0xFFE3DEFA)),
                Expanded(flex: 11, child: statusCell),
                const VerticalDivider(width: 20, color: Color(0xFFE3DEFA)),
                Expanded(flex: 8, child: submittedCell),
                const VerticalDivider(width: 20, color: Color(0xFFE3DEFA)),
                Expanded(flex: 8, child: updatedCell),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _DateMetaCell extends StatelessWidget {
  const _DateMetaCell({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            color: Color(0xFF6B7280),
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            const Icon(
              Icons.calendar_today_outlined,
              size: 16,
              color: Color(0xFF6D28D9),
            ),
            const SizedBox(width: 7),
            Flexible(
              child: Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Color(0xFF1F2937),
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _StatusPillBadge extends StatelessWidget {
  const _StatusPillBadge({required this.status});

  final String status;

  @override
  Widget build(BuildContext context) {
    final s = status.toUpperCase();
    late final Color bg;
    late final Color border;
    late final Color fg;
    late final IconData icon;
    late final String label;

    if (s == 'APPROVED' ||
        s == 'LOAN_APPROVED' ||
        s == 'ACTIVE' ||
        s == 'PAYMENT_SUCCESSFUL') {
      bg = const Color(0xFFDCFCE7);
      border = const Color(0xFF86EFAC);
      fg = const Color(0xFF166534);
      icon = Icons.check_circle_outline_rounded;
      label = s == 'ACTIVE'
          ? 'Partner Active'
          : (s == 'LOAN_APPROVED' ? 'Loan Approved' : 'Approved');
    } else if (_kIncompleteDraftStatuses.contains(s)) {
      bg = const Color(0xFFFFF7ED);
      border = const Color(0xFFFDBA74);
      fg = const Color(0xFFC2410C);
      icon = Icons.pending_actions_rounded;
      label = 'Registration Incomplete';
    } else if (s.contains('REJECTED') || s == 'CANCELLED') {
      bg = const Color(0xFFFEE2E2);
      border = const Color(0xFFFCA5A5);
      fg = const Color(0xFF991B1B);
      icon = Icons.cancel_outlined;
      label = 'Rejected';
    } else if (s.contains('DOCUMENTS_REQUIRED')) {
      bg = const Color(0xFFFEF3C7);
      border = const Color(0xFFFCD34D);
      fg = const Color(0xFF92400E);
      icon = Icons.upload_file_rounded;
      label = 'Docs Required';
    } else if (s.contains('UNDER_REVIEW') ||
        s == 'SUBMITTED' ||
        s == 'LOAN_SUBMITTED' ||
        s == 'PAYMENT_VERIFICATION_PENDING') {
      bg = const Color(0xFFFEF3C7);
      border = const Color(0xFFFDE68A);
      fg = const Color(0xFFB45309);
      icon = Icons.access_time_rounded;
      label = (s == 'SUBMITTED' || s == 'LOAN_SUBMITTED')
          ? 'Submitted'
          : 'Under Review';
    } else {
      bg = const Color(0xFFEDE9FE);
      border = const Color(0xFFC4B5FD);
      fg = const Color(0xFF5B21B6);
      icon = Icons.hourglass_bottom_rounded;
      label = status.replaceAll('_', ' ');
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: fg),
          const SizedBox(width: 5),
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                label,
                maxLines: 1,
                style: TextStyle(
                  color: fg,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _IncompleteOnboardingResumeCard extends StatelessWidget {
  const _IncompleteOnboardingResumeCard({
    required this.app,
    required this.progress,
    required this.isMobile,
    required this.primaryStep,
    required this.primaryRoute,
    required this.onResumeStep,
  });

  final Map<String, dynamic> app;
  final Map<String, dynamic>? progress;
  final bool isMobile;
  final int primaryStep;
  final String primaryRoute;
  final ValueChanged<String> onResumeStep;

  @override
  Widget build(BuildContext context) {
    final s = '${app['status'] ?? 'DRAFT'}'.toUpperCase();
    final step1Done = progress?['step1_done'] == true;
    final step2Done = progress?['step2_done'] == true ||
        ('${app['funding_type'] ?? ''}'.trim().isNotEmpty &&
            ((int.tryParse('${app['current_step'] ?? 1}') ?? 1) >= 3 ||
                '${app['business_category'] ?? ''}'.trim().isNotEmpty ||
                '${app['business_experience'] ?? ''}'.trim().isNotEmpty ||
                '${app['annual_income_range'] ?? ''}'.trim().isNotEmpty ||
                '${app['annual_turnover_range'] ?? ''}'.trim().isNotEmpty));
    final step3Done = progress?['step3_done'] == true ||
        '${app['plan_code'] ?? ''}'.trim().isNotEmpty;
    final step4Done = progress?['step4_done'] == true;

    final emailOk = progress?['email_verified'] == true ||
        app['email_verified'] == true;
    final hasKyc = progress?['has_kyc'] == true;

    final missingItems = (progress?['missing_items'] as List?)
            ?.map((e) => e.toString())
            .where((e) => e.trim().isNotEmpty)
            .toList() ??
        [
          if (!emailOk && s == 'EMAIL_VERIFICATION_PENDING')
            'Verify Email address via OTP',
          if (!hasKyc && (s == 'DRAFT' || s == 'KYC_PENDING'))
            'Complete PAN & Aadhaar KYC details',
          if (!step2Done) 'Complete Financial & Funding profile (Step 2)',
          if (!step3Done) 'Select Territory & Partner Plan (Step 3)',
          if (!step4Done) 'Complete Payment or Loan Submission (Step 4)',
        ];

    final stepRows = [
      (
        step: 1,
        title: 'Step 1: Personal / Business & KYC',
        subtitle: step1Done
            ? 'Details, KYC & Email OTP verified'
            : [
                if (!emailOk) 'Email OTP pending',
                if (!hasKyc) 'Details/KYC incomplete',
              ].isEmpty
                ? 'Incomplete details or declarations'
                : [
                    if (!emailOk) 'Email OTP pending',
                    if (!hasKyc) 'Details/KYC incomplete',
                  ].join(' • '),
        done: step1Done,
        route: '/partner/onboarding/personal-details',
      ),
      (
        step: 2,
        title: 'Step 2: Financial & Funding',
        subtitle: step2Done
            ? 'Financial details saved'
            : 'Fill income/turnover, budget & funding type',
        done: step2Done,
        route: '/partner/onboarding/financial-details',
      ),
      (
        step: 3,
        title: 'Step 3: Zone & Plan Selection',
        subtitle: step3Done
            ? 'Plan & territory selection saved'
            : 'Select dedicated zone preference & plan',
        done: step3Done,
        route: '/partner/onboarding/zone-selection',
      ),
      (
        step: 4,
        title: 'Step 4: Payment / Loan Submission',
        subtitle: step4Done
            ? 'Final submission completed'
            : 'Complete payment or submit loan application',
        done: step4Done,
        route: '/partner/onboarding/payment',
      ),
    ];

    return Container(
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFFFFBF5), Color(0xFFF7F4FF)],
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFFDBA74), width: 1.25),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFFF97316).withValues(alpha: 0.08),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      padding: EdgeInsets.all(isMobile ? 14 : 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 10,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFEDD5),
                      borderRadius: BorderRadius.circular(11),
                      border: Border.all(color: const Color(0xFFFDBA74)),
                    ),
                    child: const Icon(
                      Icons.edit_note_rounded,
                      color: Color(0xFFC2410C),
                      size: 23,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Flexible(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Registration Incomplete — Action Required',
                          style: TextStyle(
                            color: Color(0xFF9A3412),
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Your draft is saved. Finish the remaining steps below to submit for review.',
                          style: TextStyle(
                            color:
                                const Color(0xFF7C2D12).withValues(alpha: 0.85),
                            fontSize: 12.2,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              FilledButton.icon(
                onPressed: () => onResumeStep(primaryRoute),
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF6D28D9),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                icon: const Icon(Icons.play_arrow_rounded, size: 18),
                label: Text(
                  'Resume Registration (Step $primaryStep)',
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          if (missingItems.isNotEmpty) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: missingItems
                  .map(
                    (m) => Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFEDD5),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: const Color(0xFFFED7AA)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.warning_amber_rounded,
                            size: 13,
                            color: Color(0xFFC2410C),
                          ),
                          const SizedBox(width: 5),
                          Flexible(
                            child: Text(
                              m,
                              style: const TextStyle(
                                color: Color(0xFF9A3412),
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                  .toList(),
            ),
          ],
          const SizedBox(height: 14),
          LayoutBuilder(
            builder: (context, constraints) {
              final twoCol = constraints.maxWidth >= 660;
              Widget buildTile(({int step, String title, String subtitle, bool done, String route}) item) {
                return Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: item.done
                          ? const Color(0xFF86EFAC)
                          : const Color(0xFFE2D9FB),
                    ),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 28,
                        height: 28,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: item.done
                              ? const Color(0xFFDCFCE7)
                              : const Color(0xFFF3E8FF),
                        ),
                        child: Icon(
                          item.done
                              ? Icons.check_rounded
                              : Icons.edit_outlined,
                          size: 15,
                          color: item.done
                              ? const Color(0xFF15803D)
                              : const Color(0xFF6D28D9),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              item.title,
                              style: const TextStyle(
                                color: Color(0xFF111827),
                                fontSize: 12.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            Text(
                              item.subtitle,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Color(0xFF6B7280),
                                fontSize: 11,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton(
                        onPressed: () => onResumeStep(item.route),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFF6D28D9),
                          side: const BorderSide(color: Color(0xFFD8CEFC)),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                        child: Text(
                          item.done ? 'Edit' : 'Complete',
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              }

              if (!twoCol) {
                return Column(
                  children: [
                    for (var i = 0; i < stepRows.length; i++) ...[
                      buildTile(stepRows[i]),
                      if (i < stepRows.length - 1) const SizedBox(height: 8),
                    ],
                  ],
                );
              }

              return Column(
                children: [
                  Row(
                    children: [
                      Expanded(child: buildTile(stepRows[0])),
                      const SizedBox(width: 10),
                      Expanded(child: buildTile(stepRows[1])),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(child: buildTile(stepRows[2])),
                      const SizedBox(width: 10),
                      Expanded(child: buildTile(stepRows[3])),
                    ],
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _TrackerPipelineCard extends StatelessWidget {
  const _TrackerPipelineCard({
    required this.status,
    required this.isIncomplete,
    required this.isLoanFlow,
    required this.isCompact,
  });

  final String status;
  final bool isIncomplete;
  final bool isLoanFlow;
  final bool isCompact;

  int get _activeStage {
    if (isIncomplete) return -1;
    final s = status.toUpperCase();
    if (s == 'ACTIVE' || s == 'PAYMENT_SUCCESSFUL') return 3;
    if (s == 'APPROVED' ||
        s == 'LOAN_APPROVED' ||
        s.contains('REJECTED') ||
        s == 'CANCELLED') {
      return 2;
    }
    if (s.contains('UNDER_REVIEW') ||
        s == 'LOAN_SUBMITTED' ||
        s == 'SUBMITTED' ||
        s.contains('DOCUMENTS_REQUIRED') ||
        s == 'PAYMENT_VERIFICATION_PENDING') {
      return 1;
    }
    return 0;
  }

  @override
  Widget build(BuildContext context) {
    final stage = _activeStage;
    final su = status.toUpperCase();
    final rejected = su.contains('REJECTED') || su == 'CANCELLED';
    final steps = [
      (
        title: isIncomplete
            ? 'Application\nIn Draft'
            : 'Application\nSubmitted',
        sub: isIncomplete
            ? 'Complete pending steps to submit your application.'
            : (isLoanFlow
                ? 'Your loan application has been received.'
                : 'Your partner application has been received.'),
        icon: isIncomplete ? Icons.edit_note_rounded : Icons.check_rounded,
      ),
      (
        title: isIncomplete ? 'KYC & Application\nReview' : 'Under Review',
        sub: isIncomplete
            ? 'Verification begins automatically after Step 4 submission.'
            : (isLoanFlow
                ? 'Our finance team is verifying your details and documents.'
                : 'Our team is verifying your details and KYC documents.'),
        icon: Icons.access_time_rounded,
      ),
      (
        title: 'Decision & Approval',
        sub: isLoanFlow
            ? 'Loan approval decision will be shared with you shortly.'
            : 'Onboarding approval status will be updated shortly.',
        icon: rejected ? Icons.close_rounded : Icons.check_rounded,
      ),
      (
        title: 'Partner Activation',
        sub: isLoanFlow
            ? 'Your partner account will be activated after loan approval.'
            : 'Your partner account activates upon successful verification.',
        icon: Icons.rocket_launch_outlined,
      ),
    ];

    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFFFAF9FF),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE3DEFA)),
      ),
      padding: EdgeInsets.symmetric(
        horizontal: isCompact ? 14 : 22,
        vertical: 18,
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth < 680) {
            return Column(
              children: List.generate(steps.length, (idx) {
                final done = idx < stage || (stage == 3 && idx == 3);
                final current = idx == stage && stage < 3;
                final s = steps[idx];
                return Padding(
                  padding: EdgeInsets.only(
                    bottom: idx < steps.length - 1 ? 14 : 0,
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _PipelineCircle(
                        icon: done ? Icons.check_rounded : s.icon,
                        done: done,
                        current: current,
                        rejected: rejected && idx == 2,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              s.title.replaceAll('\n', ' '),
                              style: TextStyle(
                                color: current
                                    ? const Color(0xFF6D28D9)
                                    : const Color(0xFF1F2937),
                                fontSize: 13.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              s.sub,
                              style: const TextStyle(
                                color: Color(0xFF6B7280),
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              }),
            );
          }

          return Column(
            children: [
              Row(
                children: List.generate(steps.length * 2 - 1, (i) {
                  if (i.isOdd) {
                    final segIdx = i ~/ 2;
                    final passed = segIdx < stage;
                    return Expanded(
                      child: Container(
                        height: 3,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(2),
                          gradient: passed
                              ? const LinearGradient(
                                  colors: [
                                    Color(0xFF10B981),
                                    Color(0xFF7C3AED),
                                  ],
                                )
                              : null,
                          color: passed ? null : const Color(0xFFE5E7EB),
                        ),
                      ),
                    );
                  }
                  final idx = i ~/ 2;
                  final done = idx < stage || (stage == 3 && idx == 3);
                  final current = idx == stage && stage < 3;
                  return _PipelineCircle(
                    icon: done ? Icons.check_rounded : steps[idx].icon,
                    done: done,
                    current: current,
                    rejected: rejected && idx == 2,
                  );
                }),
              ),
              const SizedBox(height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: List.generate(steps.length, (idx) {
                  final current = idx == stage && stage < 3;
                  final s = steps[idx];
                  return Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: Column(
                        children: [
                          Text(
                            s.title,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: current
                                  ? const Color(0xFF6D28D9)
                                  : const Color(0xFF111827),
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                              height: 1.25,
                            ),
                          ),
                          const SizedBox(height: 5),
                          Text(
                            s.sub,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: Color(0xFF6B7280),
                              fontSize: 11.5,
                              height: 1.35,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _PipelineCircle extends StatelessWidget {
  const _PipelineCircle({
    required this.icon,
    required this.done,
    required this.current,
    this.rejected = false,
  });

  final IconData icon;
  final bool done;
  final bool current;
  final bool rejected;

  @override
  Widget build(BuildContext context) {
    if (rejected) {
      return Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: const RadialGradient(
            center: Alignment(-0.3, -0.35),
            colors: [Color(0xFFFCA5A5), Color(0xFFEF4444), Color(0xFFB91C1C)],
          ),
          border: Border.all(color: Colors.white, width: 1.4),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFFEF4444).withValues(alpha: 0.38),
              blurRadius: 12,
            ),
          ],
        ),
        child: const Icon(Icons.close_rounded, color: Colors.white, size: 19),
      );
    }
    if (done) {
      return Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: const RadialGradient(
            center: Alignment(-0.3, -0.35),
            colors: [Color(0xFF6EE7B7), Color(0xFF10B981), Color(0xFF047857)],
          ),
          border: Border.all(color: Colors.white, width: 1.4),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF10B981).withValues(alpha: 0.35),
              blurRadius: 10,
            ),
          ],
        ),
        child: const Icon(Icons.check_rounded, color: Colors.white, size: 20),
      );
    }
    if (current) {
      return Container(
        width: 38,
        height: 38,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: const RadialGradient(
            center: Alignment(-0.3, -0.35),
            colors: [Color(0xFFC084FC), Color(0xFF7C3AED), Color(0xFF4C1D95)],
          ),
          border: Border.all(color: const Color(0xFFE9D5FF), width: 1.5),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF7C3AED).withValues(alpha: 0.45),
              blurRadius: 16,
              spreadRadius: 2,
            ),
          ],
        ),
        child: Icon(icon, color: Colors.white, size: 19),
      );
    }
    return Container(
      width: 36,
      height: 36,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: const Color(0xFFF3F0FF),
        border: Border.all(color: const Color(0xFFD6CEE9), width: 1.4),
      ),
      child: Icon(icon, color: const Color(0xFF6B7280), size: 18),
    );
  }
}

class _ApplicationDetailsCard extends StatelessWidget {
  const _ApplicationDetailsCard({
    required this.app,
    required this.uploadingDoc,
    required this.onDownloadSummary,
    required this.onUploadRequestedDoc,
  });

  final Map<String, dynamic> app;
  final bool uploadingDoc;
  final VoidCallback onDownloadSummary;
  final ValueChanged<String> onUploadRequestedDoc;

  @override
  Widget build(BuildContext context) {
    final regType = '${app['registration_type'] ?? 'INDIVIDUAL'}'.toUpperCase();
    final isBusiness = regType == 'BUSINESS';
    final earningLabel = isBusiness ? 'Annual Turnover' : 'Earning Type';
    final earningVal = isBusiness
        ? (app['annual_turnover_range']?.toString().trim().isNotEmpty == true
            ? app['annual_turnover_range'].toString()
            : 'Provided during onboarding')
        : (() {
            final et = app['earning_type']?.toString().trim() ?? '';
            final inc = app['annual_income_range']?.toString().trim() ?? '';
            if (et.isNotEmpty && inc.isNotEmpty) return '$et ($inc)';
            if (et.isNotEmpty) return et;
            if (inc.isNotEmpty) return inc;
            return 'Not specified';
          })();

    final planRaw = '${app['plan_code'] ?? ''}'
        .toLowerCase()
        .replaceAll('edushamiit_', '')
        .replaceAll('_', ' ')
        .trim();
    final planDisplay = planRaw.isEmpty
        ? 'Not selected'
        : (() {
            final t = planRaw
                .split(' ')
                .where((w) => w.isNotEmpty)
                .map((w) => '${w[0].toUpperCase()}${w.substring(1)}')
                .join(' ');
            return t.toLowerCase().endsWith('plan') ? t : '$t Plan';
          })();

    final fundingRaw = '${app['funding_type'] ?? 'SELF_FUNDED'}'.toUpperCase();
    final fundingDisplay = fundingRaw == 'LOAN' ? 'Loan' : 'Self Funded';

    final missing = (app['missing_info_requests'] as List? ?? const [])
        .map((e) => e is Map ? '${e['label'] ?? e['message'] ?? e}' : '$e')
        .where((e) => e.trim().isNotEmpty)
        .toList();

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE3DEFA)),
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Row(
            children: [
              Icon(Icons.layers_rounded, color: Color(0xFF6D28D9), size: 19),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Application Details',
                  style: TextStyle(
                    color: Color(0xFF5B21B6),
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          _DetailKeyRow(
            icon: Icons.person_outline_rounded,
            label: 'Registration Type',
            value: isBusiness
                ? 'Business (Company / Organization)'
                : 'Personal (Individual Partner)',
          ),
          _DetailKeyRow(
            icon: Icons.payments_outlined,
            label: earningLabel,
            value: earningVal,
          ),
          _DetailKeyRow(
            icon: Icons.my_location_outlined,
            label: 'Selected Zone',
            value: app['zone_summary']?.toString().trim().isNotEmpty == true
                ? app['zone_summary'].toString()
                : 'Open National',
          ),
          _DetailKeyRow(
            icon: Icons.layers_outlined,
            label: 'Selected Plan',
            value: planDisplay,
            valueColor: const Color(0xFF6D28D9),
          ),
          _DetailKeyRow(
            icon: Icons.account_balance_outlined,
            label: 'Funding Option',
            value: fundingDisplay,
            showDivider: false,
          ),
          if (missing.isNotEmpty ||
              '${app['status'] ?? ''}'
                  .toUpperCase()
                  .contains('DOCUMENTS_REQUIRED')) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFFFFBEB),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFFDE68A)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      Icon(
                        Icons.upload_file_rounded,
                        color: Color(0xFFB45309),
                        size: 16,
                      ),
                      SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'Additional Documents Requested',
                          style: TextStyle(
                            color: Color(0xFF92400E),
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  ...missing.map(
                    (item) => Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              '• $item',
                              style: const TextStyle(
                                color: Color(0xFF78350F),
                                fontSize: 12,
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: uploadingDoc
                                ? null
                                : () => onUploadRequestedDoc(item),
                            child: const Text('Upload'),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (missing.isEmpty)
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: uploadingDoc
                            ? null
                            : () => onUploadRequestedDoc('Supporting Document'),
                        icon: const Icon(Icons.attach_file_rounded, size: 15),
                        label: const Text('Upload Requested Document'),
                      ),
                    ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 14),
          OutlinedButton.icon(
            onPressed: onDownloadSummary,
            style: OutlinedButton.styleFrom(
              foregroundColor: const Color(0xFF4C1D95),
              backgroundColor: const Color(0xFFF8F6FF),
              side: const BorderSide(color: Color(0xFFC4B5FD)),
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            icon: const Icon(Icons.download_rounded, size: 17),
            label: const Text(
              'Download Application Summary',
              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }
}

class _DetailKeyRow extends StatelessWidget {
  const _DetailKeyRow({
    required this.icon,
    required this.label,
    required this.value,
    this.valueColor,
    this.showDivider = true,
  });

  final IconData icon;
  final String label;
  final String value;
  final Color? valueColor;
  final bool showDivider;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: 16, color: const Color(0xFF6D28D9)),
              const SizedBox(width: 8),
              SizedBox(
                width: 110,
                child: Text(
                  label,
                  style: const TextStyle(
                    color: Color(0xFF1F2937),
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  value,
                  textAlign: TextAlign.right,
                  style: TextStyle(
                    color: valueColor ?? const Color(0xFF374151),
                    fontSize: 12.5,
                    fontWeight:
                        valueColor != null ? FontWeight.w800 : FontWeight.w600,
                    height: 1.35,
                  ),
                ),
              ),
            ],
          ),
        ),
        if (showDivider) const Divider(height: 1, color: Color(0xFFF1EEFA)),
      ],
    );
  }
}

class _RecentUpdatesColumn extends StatelessWidget {
  const _RecentUpdatesColumn({
    required this.app,
    required this.timeline,
    required this.reviewSla,
  });

  final Map<String, dynamic> app;
  final List<Map<String, dynamic>> timeline;
  final String reviewSla;

  @override
  Widget build(BuildContext context) {
    final items = timeline.isNotEmpty
        ? timeline
        : [
            {
              'new_status': '${app['status'] ?? 'SUBMITTED'}',
              'reason': 'Current status recorded on server.',
              'created_at': app['updated_at'] ?? app['created_at'],
            },
          ];
    final reviewComment = app['public_review_comment']?.toString().trim() ?? '';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: const Color(0xFFE3DEFA)),
          ),
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Row(
                children: [
                  Icon(
                    Icons.notifications_none_rounded,
                    color: Color(0xFF6D28D9),
                    size: 19,
                  ),
                  SizedBox(width: 8),
                  Text(
                    'Recent Updates',
                    style: TextStyle(
                      color: Color(0xFF1E1B4B),
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              ...List.generate(items.length, (i) {
                final entry = items[i];
                final isLatest = i == 0;
                final isLast = i == items.length - 1;
                final st = '${entry['new_status'] ?? 'UPDATE'}'.toUpperCase();
                final dotColor = st == 'REJECTED'
                    ? const Color(0xFFEF4444)
                    : (isLatest
                        ? const Color(0xFF7C3AED)
                        : (st == 'APPROVED' ||
                                st == 'ACTIVE' ||
                                st == 'SUBMITTED' ||
                                st == 'LOAN_SUBMITTED'
                            ? const Color(0xFF10B981)
                            : const Color(0xFFD1D5DB)));
                final dateParts = _splitTrackerDateTime(entry['created_at']);

                return IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SizedBox(
                        width: 24,
                        child: Column(
                          children: [
                            const SizedBox(height: 8),
                            Container(
                              width: 18,
                              height: 18,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: dotColor,
                                border: dotColor == const Color(0xFFD1D5DB)
                                    ? Border.all(
                                        color: const Color(0xFFCBD5E1),
                                      )
                                    : null,
                              ),
                              child: dotColor == const Color(0xFFD1D5DB)
                                  ? null
                                  : const Icon(
                                      Icons.check_rounded,
                                      size: 12,
                                      color: Colors.white,
                                    ),
                            ),
                            if (!isLast)
                              Expanded(
                                child: Container(
                                  width: 2,
                                  color: const Color(0xFFE3DEFA),
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Container(
                          margin: EdgeInsets.only(bottom: isLast ? 0 : 10),
                          padding: EdgeInsets.symmetric(
                            horizontal: isLatest ? 12 : 4,
                            vertical: isLatest ? 10 : 6,
                          ),
                          decoration: isLatest
                              ? BoxDecoration(
                                  color: const Color(0xFFF6F4FF),
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: const Color(0xFFE3DEFA),
                                  ),
                                )
                              : null,
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      _humanStatusTitle(st),
                                      style: TextStyle(
                                        color: isLatest
                                            ? const Color(0xFF5B21B6)
                                            : const Color(0xFF1F2937),
                                        fontSize: 13,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      '${entry['reason'] ?? 'Status updated.'}',
                                      style: const TextStyle(
                                        color: Color(0xFF4B5563),
                                        fontSize: 12,
                                        height: 1.35,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Text(
                                    dateParts.date,
                                    style: const TextStyle(
                                      color: Color(0xFF4B5563),
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  if (dateParts.time.isNotEmpty)
                                    Text(
                                      dateParts.time,
                                      style: const TextStyle(
                                        color: Color(0xFF6B7280),
                                        fontSize: 10.5,
                                      ),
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
              }),
              if (reviewComment.isNotEmpty) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(11),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF9F8FF),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFFDCD8F0)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Reviewer Note',
                        style: TextStyle(
                          color: Color(0xFF5B21B6),
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        reviewComment,
                        style: const TextStyle(
                          color: Color(0xFF374151),
                          fontSize: 12,
                          height: 1.4,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        Container(
          decoration: BoxDecoration(
            color: const Color(0xFFF4F1FF),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFFDCD6FA)),
          ),
          padding: const EdgeInsets.all(14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(
                Icons.info_outline_rounded,
                color: Color(0xFF6D28D9),
                size: 18,
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Estimated Time',
                      style: TextStyle(
                        color: Color(0xFF5B21B6),
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      'Review usually takes $reviewSla. We\'ll notify you once a decision is made.',
                      style: const TextStyle(
                        color: Color(0xFF4B5563),
                        fontSize: 12,
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _StatusAndHelpColumn extends StatelessWidget {
  const _StatusAndHelpColumn({
    required this.status,
    required this.isIncomplete,
    required this.primaryStep,
    required this.onContinueRegistration,
    required this.isLoanFlow,
    required this.supportPhone,
    required this.supportEmail,
    required this.supportWhatsappHref,
    required this.onLaunchUri,
  });

  final String status;
  final bool isIncomplete;
  final int primaryStep;
  final VoidCallback onContinueRegistration;
  final bool isLoanFlow;
  final String supportPhone;
  final String supportEmail;
  final String supportWhatsappHref;
  final ValueChanged<String> onLaunchUri;

  @override
  Widget build(BuildContext context) {
    final s = status.toUpperCase();
    late final String heading;
    late final String body;
    late final IconData primaryIcon;
    late final Color badgeColor;

    if (isIncomplete) {
      heading = 'Registration Incomplete';
      body =
          'Step $primaryStep needs your attention. Complete your pending verification, KYC, or Step 4 submission.';
      primaryIcon = Icons.pending_actions_rounded;
      badgeColor = const Color(0xFFF97316);
    } else if (s == 'APPROVED' ||
        s == 'LOAN_APPROVED' ||
        s == 'ACTIVE' ||
        s == 'PAYMENT_SUCCESSFUL') {
      heading = s == 'ACTIVE'
          ? 'Partner Account Active'
          : (s == 'LOAN_APPROVED' ? 'Loan Approved' : 'Application Approved');
      body =
          'Your credentials, territory lock, and partner onboarding plan are verified.';
      primaryIcon = Icons.verified_rounded;
      badgeColor = const Color(0xFF10B981);
    } else if (s.contains('REJECTED') || s == 'CANCELLED') {
      heading = 'Application Not Approved';
      body =
          'Please inspect reviewer notes or contact our partner success desk.';
      primaryIcon = Icons.error_outline_rounded;
      badgeColor = const Color(0xFFEF4444);
    } else if (s.contains('DOCUMENTS_REQUIRED')) {
      heading = 'Documents Required';
      body =
          'Upload the requested supporting files so our team can continue your review.';
      primaryIcon = Icons.upload_file_rounded;
      badgeColor = const Color(0xFFF59E0B);
    } else {
      heading = 'Application Review in Progress';
      body = isLoanFlow
          ? 'We are carefully reviewing your loan application, financial details and submitted documents.'
          : 'We are carefully verifying your KYC credentials and application submission.';
      primaryIcon = Icons.assignment_outlined;
      badgeColor = const Color(0xFF7C3AED);
    }

    final digitsOnly = supportPhone.replaceAll(RegExp(r'[^0-9+]'), '');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFFFCFBFF), Color(0xFFF3F0FF)],
            ),
            borderRadius: BorderRadius.circular(15),
            border: Border.all(color: const Color(0xFFDCD6FA), width: 1.1),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF6D28D9).withValues(alpha: 0.08),
                blurRadius: 16,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          padding: const EdgeInsets.all(18),
          child: Column(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: SizedBox(
                  width: 96,
                  height: 96,
                  child: (isIncomplete ||
                          s == 'APPROVED' ||
                          s == 'LOAN_APPROVED' ||
                          s == 'ACTIVE' ||
                          s == 'PAYMENT_SUCCESSFUL' ||
                          s.contains('REJECTED') ||
                          s == 'CANCELLED' ||
                          s.contains('DOCUMENTS_REQUIRED'))
                      ? Stack(
                          alignment: Alignment.center,
                          children: [
                            Container(
                              width: 72,
                              height: 72,
                              decoration: BoxDecoration(
                                color: badgeColor.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(
                                  color: badgeColor.withValues(alpha: 0.4),
                                ),
                              ),
                              child: Icon(primaryIcon,
                                  size: 38, color: badgeColor),
                            ),
                            Positioned(
                              right: 6,
                              bottom: 8,
                              child: Container(
                                width: 30,
                                height: 30,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: Colors.white,
                                  border: Border.all(
                                      color: badgeColor, width: 1.8),
                                ),
                                child: Icon(
                                  Icons.search_rounded,
                                  size: 17,
                                  color: badgeColor,
                                ),
                              ),
                            ),
                          ],
                        )
                      : Image.asset(
                          'assets/images/partner_tracker_clipboard_3d.jpg',
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => Stack(
                            alignment: Alignment.center,
                            children: [
                              Container(
                                width: 72,
                                height: 72,
                                decoration: BoxDecoration(
                                  color: badgeColor.withValues(alpha: 0.12),
                                  borderRadius: BorderRadius.circular(18),
                                ),
                                child: Icon(primaryIcon,
                                    size: 36, color: badgeColor),
                              ),
                            ],
                          ),
                        ),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                heading,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Color(0xFF111827),
                  fontSize: 15.5,
                  fontWeight: FontWeight.w800,
                  height: 1.25,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                body,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Color(0xFF6B7280),
                  fontSize: 12,
                  height: 1.45,
                ),
              ),
              if (isIncomplete) ...[
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: onContinueRegistration,
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF6D28D9),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 11),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    icon: const Icon(Icons.arrow_forward_rounded, size: 17),
                    label: Text(
                      'Continue Step $primaryStep',
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        Container(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: const Color(0xFFE3DEFA)),
          ),
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Row(
                children: [
                  Icon(
                    Icons.headset_mic_outlined,
                    color: Color(0xFF6D28D9),
                    size: 20,
                  ),
                  SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Need Help?',
                          style: TextStyle(
                            color: Color(0xFF5B21B6),
                            fontSize: 14.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          'Get in touch with our partner success team.',
                          style: TextStyle(
                            color: Color(0xFF6B7280),
                            fontSize: 11.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              _SupportActionButton(
                icon: Icons.call_outlined,
                label: supportPhone,
                onTap: () => onLaunchUri('tel:$digitsOnly'),
              ),
              const SizedBox(height: 8),
              _SupportActionButton(
                icon: Icons.mail_outline_rounded,
                label: supportEmail,
                onTap: () => onLaunchUri('mailto:$supportEmail'),
              ),
              const SizedBox(height: 8),
              _SupportActionButton(
                icon: Icons.chat_bubble_outline_rounded,
                label: 'Chat on WhatsApp',
                onTap: () => onLaunchUri(
                  supportWhatsappHref.isNotEmpty
                      ? supportWhatsappHref
                      : 'https://wa.me/${digitsOnly.replaceAll('+', '')}',
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _SupportActionButton extends StatelessWidget {
  const _SupportActionButton({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return OutlinedButton(
      onPressed: onTap,
      style: OutlinedButton.styleFrom(
        alignment: Alignment.centerLeft,
        foregroundColor: const Color(0xFF1F2937),
        backgroundColor: const Color(0xFFFCFBFF),
        side: const BorderSide(color: Color(0xFFD9D2F8)),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
        ),
      ),
      child: Row(
        children: [
          Icon(icon, size: 17, color: const Color(0xFF6D28D9)),
          const SizedBox(width: 10),
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                label,
                maxLines: 1,
                style: const TextStyle(
                  color: Color(0xFF1F2937),
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _EmptyLookupState extends StatelessWidget {
  const _EmptyLookupState({
    required this.supportPhone,
    required this.supportEmail,
    required this.onLaunchUri,
    this.onTrySampleHint,
  });

  final String supportPhone;
  final String supportEmail;
  final ValueChanged<String> onLaunchUri;
  final VoidCallback? onTrySampleHint;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFFF6F5FF),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE3DEFA)),
      ),
      padding: const EdgeInsets.all(22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(
                Icons.manage_search_rounded,
                color: Color(0xFF6D28D9),
                size: 22,
              ),
              SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Enter Your Application or Loan Reference Above',
                  style: TextStyle(
                    color: Color(0xFF111827),
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          const Text(
            'Use your ESH-PART-... application ID or LOAN-ESH-... loan reference number to inspect KYC progress, reviewer updates, missing document uploads, and partner activation status.',
            style: TextStyle(
              color: Color(0xFF4B5563),
              fontSize: 13,
              height: 1.45,
            ),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 10,
            runSpacing: 8,
            children: [
              ActionChip(
                avatar: const Icon(
                  Icons.call_outlined,
                  size: 16,
                  color: Color(0xFF6D28D9),
                ),
                label: Text(supportPhone),
                backgroundColor: Colors.white,
                side: const BorderSide(color: Color(0xFFD9D2F8)),
                onPressed: () => onLaunchUri(
                  'tel:${supportPhone.replaceAll(RegExp(r'[^0-9+]'), '')}',
                ),
              ),
              ActionChip(
                avatar: const Icon(
                  Icons.mail_outline_rounded,
                  size: 16,
                  color: Color(0xFF6D28D9),
                ),
                label: Text(supportEmail),
                backgroundColor: Colors.white,
                side: const BorderSide(color: Color(0xFFD9D2F8)),
                onPressed: () => onLaunchUri('mailto:$supportEmail'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

String _humanStatusTitle(String status) {
  switch (status.toUpperCase()) {
    case 'DRAFT':
      return 'Onboarding Draft Initialized';
    case 'EMAIL_VERIFICATION_PENDING':
      return 'Email OTP Verification Pending';
    case 'PHONE_VERIFICATION_PENDING':
      return 'Mobile OTP Verification Pending';
    case 'KYC_PENDING':
      return 'KYC Details Pending';
    case 'FINANCIAL_DETAILS_PENDING':
      return 'Financial Details Next (Step 2)';
    case 'ZONE_SELECTION_PENDING':
      return 'Zone Selection Next (Step 3)';
    case 'PLAN_SELECTION_PENDING':
      return 'Plan Selection Pending (Step 3)';
    case 'PAYMENT_PENDING':
      return 'Payment Pending (Step 4)';
    case 'PAYMENT_VERIFICATION_PENDING':
      return 'Payment Verification Under Review';
    case 'UNDER_REVIEW':
    case 'KYC_UNDER_REVIEW':
    case 'LOAN_UNDER_REVIEW':
    case 'VERIFICATION_PENDING':
      return 'Application Under Review';
    case 'SUBMITTED':
    case 'LOAN_SUBMITTED':
      return 'Application Submitted';
    case 'DOCUMENTS_REQUIRED':
    case 'KYC_DOCUMENTS_REQUIRED':
    case 'LOAN_DOCUMENTS_REQUIRED':
      return 'Additional Documents Requested';
    case 'APPROVED':
    case 'LOAN_APPROVED':
      return 'Application Approved';
    case 'PAYMENT_SUCCESSFUL':
    case 'ACTIVE':
      return 'Partner Account Activated';
    case 'REJECTED':
    case 'KYC_REJECTED':
    case 'LOAN_REJECTED':
      return 'Application Not Approved';
    case 'CANCELLED':
      return 'Application Cancelled';
    default:
      final words = status
          .trim()
          .split('_')
          .where((w) => w.isNotEmpty)
          .map((w) => '${w[0].toUpperCase()}${w.substring(1).toLowerCase()}')
          .join(' ');
      return words.isNotEmpty ? words : 'Application Updated';
  }
}

String _formatTrackerDateTime(dynamic raw) {
  final dt = DateTime.tryParse('${raw ?? ''}')?.toLocal();
  if (dt == null) return '${raw ?? '—'}';
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  final hour12 = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
  final amPm = dt.hour >= 12 ? 'PM' : 'AM';
  final min = dt.minute.toString().padLeft(2, '0');
  final hr = hour12.toString().padLeft(2, '0');
  return '${dt.day.toString().padLeft(2, '0')} ${months[dt.month - 1]} ${dt.year}, $hr:$min $amPm';
}

({String date, String time}) _splitTrackerDateTime(dynamic raw) {
  final dt = DateTime.tryParse('${raw ?? ''}')?.toLocal();
  if (dt == null) return (date: '${raw ?? '—'}', time: '');
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  final hour12 = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
  final amPm = dt.hour >= 12 ? 'PM' : 'AM';
  final min = dt.minute.toString().padLeft(2, '0');
  final hr = hour12.toString().padLeft(2, '0');
  return (
    date: '${dt.day.toString().padLeft(2, '0')} ${months[dt.month - 1]} ${dt.year}',
    time: '$hr:$min $amPm',
  );
}

class _TrackerResumeOtpDialog extends StatefulWidget {
  const _TrackerResumeOtpDialog({
    required this.lookupRef,
    required this.initialMaskedEmail,
  });

  final String lookupRef;
  final String initialMaskedEmail;

  @override
  State<_TrackerResumeOtpDialog> createState() =>
      _TrackerResumeOtpDialogState();
}

class _TrackerResumeOtpDialogState extends State<_TrackerResumeOtpDialog> {
  final _otpCtrl = TextEditingController();
  bool _sending = false;
  bool _verifying = false;
  bool _otpSent = false;
  String? _sentTarget;
  String? _dialogErr;

  @override
  void initState() {
    super.initState();
    if (widget.initialMaskedEmail.trim().isNotEmpty) {
      _sentTarget = widget.initialMaskedEmail.trim();
    }
  }

  @override
  void dispose() {
    _otpCtrl.dispose();
    super.dispose();
  }

  Future<void> _sendOtp() async {
    setState(() {
      _sending = true;
      _dialogErr = null;
    });
    try {
      final res =
          await PartnerOnboardingSession.instance.sendResumeOtp(widget.lookupRef);
      if (!mounted) return;
      setState(() {
        _sending = false;
        _otpSent = true;
        _sentTarget =
            (res['masked_email'] ?? _sentTarget ?? 'registered email')
                .toString();
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _sending = false;
        _dialogErr = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  Future<void> _verifyAndOpen() async {
    if (_otpCtrl.text.trim().length < 6) {
      setState(() => _dialogErr = 'Enter the 6-digit Email OTP.');
      return;
    }
    setState(() {
      _verifying = true;
      _dialogErr = null;
    });
    try {
      await PartnerOnboardingSession.instance.verifyResumeOtp(
        lookupRef: widget.lookupRef,
        otpCode: _otpCtrl.text.trim(),
      );
      if (!mounted) return;
      FocusManager.instance.primaryFocus?.unfocus();
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _verifying = false;
        _dialogErr = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
      ),
      title: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: const Color(0xFFEDE9FE),
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Icon(
              Icons.lock_open_rounded,
              color: Color(0xFF6D28D9),
              size: 20,
            ),
          ),
          const SizedBox(width: 10),
          const Expanded(
            child: Text(
              'Verify Email to Resume Draft',
              style: TextStyle(
                fontSize: 16.5,
                fontWeight: FontWeight.w800,
                color: Color(0xFF111827),
              ),
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 400,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              _otpSent
                  ? 'Enter the 6-digit verification code sent to ${_sentTarget ?? "your registered email"} to securely load your saved onboarding steps.'
                  : 'To protect your KYC details on a new browser session, send a one-time verification code to ${_sentTarget ?? "your registered email"}.',
              style: const TextStyle(
                fontSize: 13,
                color: Color(0xFF4B5563),
                height: 1.45,
              ),
            ),
            const SizedBox(height: 14),
            if (!_otpSent)
              FilledButton.icon(
                onPressed: _sending ? null : _sendOtp,
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF6D28D9),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 13),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                icon: _sending
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.mark_email_read_outlined, size: 18),
                label: Text(
                  _sending ? 'Sending Code...' : 'Send Resume OTP to Email',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              )
            else ...[
              TextField(
                controller: _otpCtrl,
                keyboardType: TextInputType.number,
                maxLength: 6,
                decoration: InputDecoration(
                  labelText: '6-digit Resume OTP',
                  hintText: 'Enter code sent to ${_sentTarget ?? "your email"}',
                  counterText: '',
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: _sending ? null : _sendOtp,
                  child: const Text('Resend OTP'),
                ),
              ),
            ],
            if (_dialogErr != null) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFFFEF2F2),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFFFECACA)),
                ),
                child: Text(
                  _dialogErr!,
                  style: const TextStyle(
                    color: Color(0xFF991B1B),
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed:
              _verifying ? null : () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        if (_otpSent)
          FilledButton(
            onPressed: _verifying ? null : _verifyAndOpen,
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF6D28D9),
              foregroundColor: Colors.white,
            ),
            child: Text(_verifying ? 'Verifying...' : 'Verify & Continue'),
          ),
      ],
    );
  }
}
