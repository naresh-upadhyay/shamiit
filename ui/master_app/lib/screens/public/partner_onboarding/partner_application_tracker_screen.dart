import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shamiit_core/widgets/master_ui_kit.dart';
import 'package:url_launcher/url_launcher.dart';

import '../widgets/shamiit_design_tokens.dart';
import 'partner_onboarding_shell.dart';
import 'partner_onboarding_state.dart';

/// Screen 10 — Public Track Application Status (`/partner/application/track`)
class PartnerApplicationTrackerScreen extends StatefulWidget {
  final String? initialRef;
  const PartnerApplicationTrackerScreen({super.key, this.initialRef});

  @override
  State<PartnerApplicationTrackerScreen> createState() =>
      _PartnerApplicationTrackerScreenState();
}

class _PartnerApplicationTrackerScreenState
    extends State<PartnerApplicationTrackerScreen> {
  final _sess = PartnerOnboardingSession.instance;
  final _refCtrl = TextEditingController();
  bool _loading = false;
  bool _uploadingDoc = false;
  String? _error;
  Map<String, dynamic>? _tracking;

  @override
  void initState() {
    super.initState();
    _initLookup();
  }

  Future<void> _initLookup() async {
    await _sess.ensureLoaded();
    final ref = widget.initialRef?.trim().isNotEmpty == true
        ? widget.initialRef!.trim()
        : (_sess.loanReference ?? _sess.applicationCode ?? '');
    if (ref.isNotEmpty) {
      _refCtrl.text = ref;
      await _lookup(ref);
    }
  }

  Future<void> _lookup([String? explicitRef]) async {
    final target = (explicitRef ?? _refCtrl.text).trim();
    if (target.isEmpty) {
      setState(() => _error = 'Enter your Application Code (ESH-PART-...) or Loan Reference (LOAN-ESH-...).');
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await _sess.fetchTrackingStatus(target);
      if (!mounted) return;
      setState(() => _tracking = data);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _tracking = null;
        _error = e.toString();
      });
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _uploadRequestedDocument() async {
    if (_sess.applicationId == null || _sess.resumeToken == null) {
      showMasterToast(
        context,
        'Open this tracker from the browser session where your application draft is active to upload requested documents.',
        isError: true,
      );
      return;
    }
    final res = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['pdf', 'png', 'jpg', 'jpeg', 'webp'],
      withData: true,
    );
    if (res == null || res.files.isEmpty || res.files.first.bytes == null) {
      return;
    }
    setState(() => _uploadingDoc = true);
    try {
      final f = res.files.first;
      await _sess.uploadDocument(
        bytes: f.bytes!,
        filename: f.name,
        docType: 'requested_document',
        docLabel: f.name,
      );
      if (!mounted) return;
      showMasterToast(context, 'Requested document uploaded cleanly.');
      await _lookup(_refCtrl.text);
    } catch (e) {
      if (mounted) showMasterToast(context, e.toString(), isError: true);
    } finally {
      if (mounted) setState(() => _uploadingDoc = false);
    }
  }

  int _stageIndex(String status) {
    final s = status.toUpperCase();
    if (s == 'ACTIVE') return 3;
    if (s.contains('VERIFY') ||
        s == 'LOAN_APPROVED' ||
        s == 'PARTNER_ACTIVATION_PENDING' ||
        s == 'PAYMENT_VERIFICATION_PENDING') {
      return 2;
    }
    if (s.contains('REVIEW') ||
        s.contains('SUBMITTED') ||
        s.contains('DOCUMENTS_REQUIRED') ||
        s == 'KYC_UNDER_REVIEW') {
      return 1;
    }
    return 0;
  }

  @override
  void dispose() {
    _refCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.of(context).size.width;
    final isMobile = w < 780;
    final app = (_tracking?['application'] as Map?)?.cast<String, dynamic>();
    final loan = (_tracking?['loan'] as Map?)?.cast<String, dynamic>();
    final timeline = ((_tracking?['timeline'] as List?) ?? [])
        .whereType<Map>()
        .map((e) => e.cast<String, dynamic>())
        .toList();
    final missingReqs = ((app?['missing_info_requests'] as List?) ?? [])
        .map((e) => e is Map ? '${e['item'] ?? e['message'] ?? e}' : '$e')
        .where((e) => e.trim().isNotEmpty)
        .toList();

    final refLabel = loan?['loan_reference']?.toString().isNotEmpty == true
        ? '${loan!['loan_reference']}'
        : '${app?['application_code'] ?? _refCtrl.text.trim()}';
    final statusStr = '${app?['status'] ?? 'DRAFT'}';
    final stageIdx = _stageIndex(statusStr);

    return PartnerOnboardingShell(
      currentStep: 0,
      showStepBar: false,
      showLeftShowcase: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Top Lookup Hero Card
          Container(
            padding: EdgeInsets.all(isMobile ? 18 : 28),
            decoration: BoxDecoration(
              color: ShamiitPalette.navyCard.withValues(alpha: 0.94),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                  color: ShamiitPalette.violet.withValues(alpha: 0.38)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Track Your EduSHAMIIT Partner Application',
                  style: ShamiitPalette.serif(
                    fontSize: isMobile ? 24 : 32,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Enter your Application Code (ESH-PART-...) or Loan Reference (LOAN-ESH-...) to check real-time backend verification progress.',
                  style: ShamiitPalette.sans(
                      fontSize: 13.5, color: Colors.white70),
                ),
                const SizedBox(height: 18),
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    SizedBox(
                      width: isMobile ? double.infinity : 420,
                      child: TextField(
                        controller: _refCtrl,
                        style: const TextStyle(color: Colors.white),
                        onSubmitted: (_) => _lookup(),
                        decoration: InputDecoration(
                          hintText: 'e.g. LOAN-ESH-2026-... or ESH-PART-...',
                          hintStyle: const TextStyle(color: Colors.white38),
                          filled: true,
                          fillColor: Colors.white.withValues(alpha: 0.08),
                          prefixIcon: const Icon(Icons.search_rounded,
                              color: ShamiitPalette.cyan),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide(
                                color: Colors.white.withValues(alpha: 0.2)),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide(
                                color: Colors.white.withValues(alpha: 0.2)),
                          ),
                        ),
                      ),
                    ),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: ShamiitPalette.ctaGradient,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: ElevatedButton.icon(
                        onPressed: _loading ? null : () => _lookup(),
                        icon: _loading
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                    strokeWidth: 2, color: Colors.white),
                              )
                            : const Icon(Icons.track_changes_rounded, size: 18),
                        label: const Text('Track Status',
                            style: TextStyle(fontWeight: FontWeight.w700)),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.transparent,
                          shadowColor: Colors.transparent,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 22, vertical: 16),
                        ),
                      ),
                    ),
                  ],
                ),
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.red.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                          color: Colors.redAccent.withValues(alpha: 0.4)),
                    ),
                    child: Text(
                      _error!,
                      style: const TextStyle(color: Colors.white, fontSize: 13),
                    ),
                  ),
                ],
              ],
            ),
          ),

          if (app != null) ...[
            const SizedBox(height: 22),
            // Pipeline & Reference Strip
            Container(
              padding: EdgeInsets.all(isMobile ? 16 : 24),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 12,
                    runSpacing: 10,
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            refLabel,
                            style: ShamiitPalette.sans(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                              color: ShamiitPalette.ink,
                            ),
                          ),
                          IconButton(
                            tooltip: 'Copy Reference ID',
                            icon: const Icon(Icons.copy_rounded, size: 17),
                            onPressed: () {
                              Clipboard.setData(ClipboardData(text: refLabel));
                              showMasterToast(
                                  context, 'Reference ID copied.');
                            },
                          ),
                        ],
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 6),
                        decoration: BoxDecoration(
                          color: statusStr == 'ACTIVE'
                              ? const Color(0xFFDCFCE7)
                              : (statusStr.contains('REJECT')
                                  ? const Color(0xFFFEE2E2)
                                  : const Color(0xFFEDE9FE)),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          statusStr.replaceAll('_', ' '),
                          style: ShamiitPalette.sans(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: statusStr == 'ACTIVE'
                                ? const Color(0xFF15803D)
                                : (statusStr.contains('REJECT')
                                    ? const Color(0xFFB91C1C)
                                    : ShamiitPalette.violet),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  _TrackerPipeline(activeIndex: stageIdx, status: statusStr),
                ],
              ),
            ),

            const SizedBox(height: 20),

            // Two-column Details & Recent Updates
            isMobile
                ? Column(
                    children: [
                      _DetailsColumn(
                        app: app,
                        loan: loan,
                        missingReqs: missingReqs,
                        uploadingDoc: _uploadingDoc,
                        onUploadDoc: _uploadRequestedDocument,
                        onDownloadSummary: () {
                          final url = Uri.parse(
                              _sess.trackingSummaryDownloadUrl(refLabel));
                          launchUrl(url, mode: LaunchMode.externalApplication);
                        },
                      ),
                      const SizedBox(height: 16),
                      _UpdatesColumn(
                        app: app,
                        timeline: timeline,
                      ),
                    ],
                  )
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        flex: 6,
                        child: _DetailsColumn(
                          app: app,
                          loan: loan,
                          missingReqs: missingReqs,
                          uploadingDoc: _uploadingDoc,
                          onUploadDoc: _uploadRequestedDocument,
                          onDownloadSummary: () {
                            final url = Uri.parse(
                                _sess.trackingSummaryDownloadUrl(refLabel));
                            launchUrl(url,
                                mode: LaunchMode.externalApplication);
                          },
                        ),
                      ),
                      const SizedBox(width: 20),
                      Expanded(
                        flex: 5,
                        child: _UpdatesColumn(
                          app: app,
                          timeline: timeline,
                        ),
                      ),
                    ],
                  ),
          ],
        ],
      ),
    );
  }
}

class _TrackerPipeline extends StatelessWidget {
  final int activeIndex;
  final String status;
  const _TrackerPipeline({required this.activeIndex, required this.status});

  @override
  Widget build(BuildContext context) {
    const stages = [
      'Application Submitted',
      'Under Review / Credit',
      'Verification Complete',
      'Partner Activated',
    ];
    return Wrap(
      spacing: 12,
      runSpacing: 10,
      children: [
        for (var i = 0; i < stages.length; i++)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: i <= activeIndex
                  ? (status == 'ACTIVE' || i < activeIndex
                      ? const Color(0xFFECFDF5)
                      : const Color(0xFFF5F3FF))
                  : const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: i <= activeIndex
                    ? (status == 'ACTIVE' || i < activeIndex
                        ? const Color(0xFF10B981)
                        : ShamiitPalette.violet)
                    : ShamiitPalette.borderLight,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  i < activeIndex || status == 'ACTIVE'
                      ? Icons.check_circle_rounded
                      : (i == activeIndex
                          ? Icons.pending_rounded
                          : Icons.radio_button_unchecked_rounded),
                  size: 17,
                  color: i < activeIndex || status == 'ACTIVE'
                      ? const Color(0xFF10B981)
                      : (i == activeIndex
                          ? ShamiitPalette.violet
                          : Colors.black38),
                ),
                const SizedBox(width: 8),
                Text(
                  stages[i],
                  style: ShamiitPalette.sans(
                    fontSize: 13,
                    fontWeight:
                        i <= activeIndex ? FontWeight.w700 : FontWeight.w500,
                    color: ShamiitPalette.ink,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _DetailsColumn extends StatelessWidget {
  final Map<String, dynamic> app;
  final Map<String, dynamic>? loan;
  final List<String> missingReqs;
  final bool uploadingDoc;
  final VoidCallback onUploadDoc;
  final VoidCallback onDownloadSummary;

  const _DetailsColumn({
    required this.app,
    required this.loan,
    required this.missingReqs,
    required this.uploadingDoc,
    required this.onUploadDoc,
    required this.onDownloadSummary,
  });

  @override
  Widget build(BuildContext context) {
    final rows = <(String, String)>[
      ('Applicant', '${app['applicant_name'] ?? 'Partner Applicant'}'),
      ('Registration Type', '${app['registration_type'] ?? 'individual'}'.toUpperCase()),
      ('Funding Track', '${app['funding_type'] ?? 'self_funded'}'.replaceAll('_', ' ').toUpperCase()),
      ('Selected Plan', '${app['plan_code'] ?? 'Not Selected'}'),
      ('Territory / Zone', '${app['zone_summary'] ?? 'Not Selected'}'),
      ('Submitted Timestamp', '${app['submitted_at'] ?? app['created_at'] ?? 'Draft'}'),
      ('Last Updated', '${app['updated_at'] ?? ''}'),
      if (loan != null)
        ('Loan Financing Ref', '${loan!['loan_reference'] ?? ''}'),
    ];

    return Column(
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(22),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(18),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Application Details',
                      style: ShamiitPalette.sans(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                        color: ShamiitPalette.ink,
                      ),
                    ),
                  ),
                  OutlinedButton.icon(
                    onPressed: onDownloadSummary,
                    icon: const Icon(Icons.download_rounded, size: 16),
                    label: const Text('Download Summary'),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              for (final r in rows)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 7),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 155,
                        child: Text(
                          r.$1,
                          style: ShamiitPalette.sans(
                              fontSize: 13, color: ShamiitPalette.inkMuted),
                        ),
                      ),
                      Expanded(
                        child: Text(
                          r.$2,
                          style: ShamiitPalette.sans(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: ShamiitPalette.ink,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        if (missingReqs.isNotEmpty ||
            '${app['status']}'.contains('DOCUMENTS_REQUIRED')) ...[
          const SizedBox(height: 16),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: const Color(0xFFFFFBEB),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFFF59E0B)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.upload_file_rounded,
                        color: Color(0xFFD97706)),
                    const SizedBox(width: 8),
                    Text(
                      'Action Required — Missing Information / Documents',
                      style: ShamiitPalette.sans(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: const Color(0xFF92400E),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                for (final req in missingReqs)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Text('• $req',
                        style: const TextStyle(color: Color(0xFF78350F))),
                  ),
                const SizedBox(height: 12),
                ElevatedButton.icon(
                  onPressed: uploadingDoc ? null : onUploadDoc,
                  icon: uploadingDoc
                      ? const SizedBox(
                          width: 15,
                          height: 15,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.cloud_upload_rounded, size: 17),
                  label: const Text('Upload Requested Document (PDF/Image)'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFD97706),
                    foregroundColor: Colors.white,
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _UpdatesColumn extends StatelessWidget {
  final Map<String, dynamic> app;
  final List<Map<String, dynamic>> timeline;

  const _UpdatesColumn({required this.app, required this.timeline});

  @override
  Widget build(BuildContext context) {
    final comment = '${app['public_review_comment'] ?? ''}'.trim();
    return Column(
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(22),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(18),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Recent Updates Timeline',
                style: ShamiitPalette.sans(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  color: ShamiitPalette.ink,
                ),
              ),
              if (comment.isNotEmpty) ...[
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF5F3FF),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Reviewer Note',
                        style: ShamiitPalette.sans(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                          color: ShamiitPalette.violet,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        comment,
                        style: ShamiitPalette.sans(
                            fontSize: 13, color: ShamiitPalette.ink),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 14),
              if (timeline.isEmpty)
                Text(
                  'No status history logged yet.',
                  style: ShamiitPalette.sans(
                      fontSize: 13, color: ShamiitPalette.inkMuted),
                )
              else
                for (final t in timeline)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          margin: const EdgeInsets.only(top: 4),
                          width: 10,
                          height: 10,
                          decoration: const BoxDecoration(
                            color: ShamiitPalette.violet,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${t['new_status'] ?? ''}'.replaceAll('_', ' '),
                                style: ShamiitPalette.sans(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                  color: ShamiitPalette.ink,
                                ),
                              ),
                              if ('${t['reason'] ?? ''}'.trim().isNotEmpty)
                                Text(
                                  '${t['reason']}',
                                  style: ShamiitPalette.sans(
                                      fontSize: 12.5,
                                      color: ShamiitPalette.inkMuted),
                                ),
                              Text(
                                '${t['created_at'] ?? ''}',
                                style: ShamiitPalette.sans(
                                    fontSize: 11, color: Colors.black45),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: ShamiitPalette.navyCard,
            borderRadius: BorderRadius.circular(18),
            border:
                Border.all(color: ShamiitPalette.violet.withValues(alpha: 0.3)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Need Help?',
                style: ShamiitPalette.sans(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Questions regarding KYC verification, dedicated territory availability, or partner loan financing? Reach our Partner Desk.',
                style: ShamiitPalette.sans(fontSize: 13, color: Colors.white70),
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  ElevatedButton.icon(
                    onPressed: () =>
                        shamiitSmartNavigate(context, '/contact'),
                    icon: const Icon(Icons.support_agent_rounded, size: 17),
                    label: const Text('Contact Partner Support'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: ShamiitPalette.violet,
                      foregroundColor: Colors.white,
                    ),
                  ),
                  if (app['status'] != 'ACTIVE')
                    OutlinedButton(
                      onPressed: () => shamiitSmartNavigate(
                          context, '/partner/onboarding/personal-details'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white,
                        side: BorderSide(
                            color: Colors.white.withValues(alpha: 0.3)),
                      ),
                      child: const Text('Resume Onboarding Wizard'),
                    ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}
