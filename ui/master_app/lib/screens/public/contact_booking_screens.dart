import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:shamiit_core/services/master_api_service.dart';
import 'package:shamiit_core/services/system_lookup_service.dart';
import 'package:shamiit_core/widgets/dropdowns/dropdowns.dart'
    show AppSearchableDropdownFormField;
import 'package:shamiit_core/widgets/platform_widgets.dart' show showPlatformToast;

import 'public_website_provider.dart';
import 'widgets/shamiit_design_tokens.dart';
import 'widgets/shamiit_public_scaffold.dart';

// ---------------------------------------------------------------------------
// 1. CONTACT US SCREEN (/contact)
// ---------------------------------------------------------------------------

class ContactScreen extends ConsumerStatefulWidget {
  const ContactScreen({super.key});

  @override
  ConsumerState<ContactScreen> createState() => _ContactScreenState();
}

class _ContactScreenState extends ConsumerState<ContactScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _companyCtrl = TextEditingController();
  final _msgCtrl = TextEditingController();

  String _inquiryType = 'Custom Software Development';
  bool _submitting = false;
  String? _referenceNo;
  String? _errorText;

  static const _defaultProjectTypes = [
    'Custom Software Development',
    'AI Agents & Workflow Automation',
    'Web & Mobile Application',
    'EduSHAMIIT ERP / B2B Partner',
    'Enterprise ERP & CRM',
    'Cloud & DevOps Modernization',
    'General Communication',
  ];

  List<String> _projectTypes = List<String>.from(_defaultProjectTypes);

  @override
  void initState() {
    super.initState();
    SystemLookupService.instance
        .getLabels('COMPANY_INQUIRY_TYPE', isPublic: true, fallback: _defaultProjectTypes)
        .then((opts) {
      if (!mounted || opts.isEmpty) return;
      setState(() {
        _projectTypes = opts;
        if (!_projectTypes.contains(_inquiryType)) _inquiryType = _projectTypes.first;
      });
    });
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _emailCtrl.dispose();
    _phoneCtrl.dispose();
    _companyCtrl.dispose();
    _msgCtrl.dispose();
    super.dispose();
  }

  Future<void> _copyText(String label, String value) async {
    await Clipboard.setData(ClipboardData(text: value));
    if (!mounted) return;
    showPlatformToast(context, '$label copied: $value');
  }

  Future<void> _submit() async {
    if (_submitting) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() {
      _submitting = true;
      _errorText = null;
    });
    try {
      final res = await MasterApiService().post('/api/public/contact', {
        'full_name': _nameCtrl.text.trim(),
        'email': _emailCtrl.text.trim(),
        'phone': _phoneCtrl.text.trim(),
        'company_name': _companyCtrl.text.trim(),
        'inquiry_type': _inquiryType,
        'message': _msgCtrl.text.trim(),
      });
      final data = res['data'] as Map<String, dynamic>? ?? {};
      if (!mounted) return;
      setState(() {
        _referenceNo = '${data['reference_number'] ?? res['reference_number'] ?? 'SHM-CT'}';
        _submitting = false;
      });
      _nameCtrl.clear();
      _emailCtrl.clear();
      _phoneCtrl.clear();
      _companyCtrl.clear();
      _msgCtrl.clear();
    } catch (e) {
      if (!mounted) return;
      final siteData = ref.read(publicWebsiteProvider);
      setState(() {
        _submitting = false;
        _errorText = 'Could not send message right now. Please try again or email ${siteData.contactEmail}.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(publicWebsiteProvider);
    final page = data.page('contact');
    final w = MediaQuery.sizeOf(context).width;
    final isWide = w >= 1020;

    final email = data.contactEmail;
    final phone = data.contactPhone;
    final location = data.locationFull;
    final legalName = data.companyLegalName;
    final llpin = data.llpinCode;

    return ShamiitPublicScaffold(
      activeNav: 'contact',
      pageKey: 'contact',
      showCtaBanner: true,
      bannerTitle: 'Looking for structured project ',
      bannerHighlight: 'scoping?',
      bannerSub:
          'Share your requirements, timeline and optional specification documents on our dedicated Start a Project intake.',
      bannerButtonLabel: 'Start a Project',
      bannerButtonRoute: '/start-a-project',
      child: Column(
        children: [
          ShamiitInnerHero(
            breadcrumbs: const [('Home', '/'), ('Contact', '/contact')],
            title: '${page['hero_title'] ?? 'Contact'}',
            highlight: '${page['hero_highlight'] ?? 'Us'}',
            subtitle:
                '${page['hero_subtitle'] ?? 'Let’s discuss your idea, project or technology requirement. Our engineering team is here to help.'}',
            primaryLabel: '${page['primary_cta_label'] ?? 'Start a Project'}',
            primaryRoute: '/start-a-project',
            onPrimary: () => shamiitSmartNavigate(context, '/start-a-project'),
            secondaryLabel: '${page['secondary_cta_label'] ?? 'Book a Meeting'}',
            secondaryRoute: '/book-a-meeting',
            onSecondary: () => shamiitSmartNavigate(context, '/book-a-meeting'),
            heroImageAsset: 'assets/images/hero_contact_3d.jpg',
            stripItems: const [
              (Icons.rocket_launch_outlined, 'Quick Response', 'Direct review from our engineering team.'),
              (Icons.groups_outlined, 'Expert Consultation', 'Practical technical and architecture guidance.'),
              (Icons.code_rounded, 'Solution-Oriented', 'From requirement scoping to production rollout.'),
              (Icons.verified_user_outlined, 'Secure & Confidential', 'Your enquiry details remain private.'),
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
                          Expanded(flex: 6, child: _buildFormCard()),
                          const SizedBox(width: 24),
                          Expanded(
                              flex: 5,
                              child: _buildChannelsColumn(
                                  email: email,
                                  phone: phone,
                                  location: location,
                                  legalName: legalName,
                                  llpin: llpin)),
                        ],
                      )
                    : Column(
                        children: [
                          _buildFormCard(),
                          const SizedBox(height: 22),
                          _buildChannelsColumn(
                              email: email,
                              phone: phone,
                              location: location,
                              legalName: legalName,
                              llpin: llpin),
                        ],
                      ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFormCard() {
    return Container(
      padding: const EdgeInsets.all(28),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: ShamiitPalette.borderLight),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF0F172A).withValues(alpha: 0.04),
            blurRadius: 20,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text('Send Us a ',
                    style: ShamiitPalette.serif(
                        fontSize: MediaQuery.sizeOf(context).width >= 600 ? 30 : 23,
                        color: ShamiitPalette.ink)),
                GradientText('Message',
                    gradient: ShamiitPalette.textDarkGradient,
                    style: ShamiitPalette.serif(
                        fontSize: MediaQuery.sizeOf(context).width >= 600 ? 30 : 23,
                        fontStyle: FontStyle.italic)),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'Tell us about your requirement and we will get back to you promptly.',
              style: ShamiitPalette.sans(
                  fontSize: 13.8, color: ShamiitPalette.inkMuted),
            ),
            const SizedBox(height: 20),

            if (_referenceNo != null)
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
                    Text('Message Received (Ref: $_referenceNo)',
                        style: ShamiitPalette.sans(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w800,
                            color: const Color(0xFF15803D))),
                    const SizedBox(height: 4),
                    Text(
                      'Thank you for contacting SHAMIIT. A confirmation has been logged and our team will respond shortly.',
                      style: ShamiitPalette.sans(
                          fontSize: 13, color: const Color(0xFF166534)),
                    ),
                  ],
                ),
              ),

            if (_errorText != null)
              Container(
                width: double.infinity,
                margin: const EdgeInsets.only(bottom: 16),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFFEF2F2),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFEF4444).withValues(alpha: 0.3)),
                ),
                child: Text(_errorText!,
                    style: ShamiitPalette.sans(
                        fontSize: 13, color: const Color(0xFFB91C1C))),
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
                            ? 'Enter your full name'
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
                                ? 'Enter a valid email'
                                : null,
                      ),
                    ),
                    SizedBox(
                      width: fw,
                      child: TextFormField(
                        controller: _phoneCtrl,
                        keyboardType: TextInputType.phone,
                        decoration: _dec('Phone Number', 'Enter your phone number',
                            Icons.phone_outlined),
                      ),
                    ),
                    SizedBox(
                      width: fw,
                      child: TextFormField(
                        controller: _companyCtrl,
                        decoration: _dec(
                            'Company / Organization',
                            'Your company or institution',
                            Icons.apartment_outlined),
                      ),
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: 14),
            AppSearchableDropdownFormField<String>.fromMenuItems(
              initialValue: _inquiryType,
              decoration: _dec(
                  'Enquiry Topic *', 'Select a topic', Icons.layers_outlined),
              items: _projectTypes
                  .map((t) => DropdownMenuItem(value: t, child: Text(t)))
                  .toList(),
              onChanged: (v) {
                if (v != null) setState(() => _inquiryType = v);
              },
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _msgCtrl,
              maxLines: 4,
              maxLength: 1000,
              decoration: _dec(
                'Message / Project Overview *',
                'Describe your idea, requirement or question...',
                Icons.edit_note_rounded,
              ),
              validator: (v) => (v == null || v.trim().length < 10)
                  ? 'Please write at least 10 characters'
                  : null,
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 16,
              runSpacing: 10,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                ShamiitGradientButton(
                  label: _submitting ? 'Sending...' : 'Send Message',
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
                    Flexible(
                      child: Text(
                        'Your information is secure and not shared with third parties.',
                        overflow: TextOverflow.ellipsis,
                        style: ShamiitPalette.sans(
                            fontSize: 12, color: ShamiitPalette.inkMuted),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildChannelsColumn({
    required String email,
    required String phone,
    required String location,
    required String legalName,
    required String llpin,
  }) {
    return Column(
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
                  Text('Get in ',
                      style: ShamiitPalette.serif(
                          fontSize: MediaQuery.sizeOf(context).width >= 600 ? 28 : 23,
                          color: ShamiitPalette.ink)),
                  GradientText('Touch',
                      gradient: ShamiitPalette.textDarkGradient,
                      style: ShamiitPalette.serif(
                          fontSize: MediaQuery.sizeOf(context).width >= 600 ? 28 : 23,
                          fontStyle: FontStyle.italic)),
                ],
              ),
              const SizedBox(height: 6),
              Text('Reach out to us directly through these verified channels.',
                  style: ShamiitPalette.sans(
                      fontSize: 13.5, color: ShamiitPalette.inkMuted)),
              const SizedBox(height: 18),
              _ChannelTile(
                icon: Icons.email_outlined,
                title: 'Email Us',
                value: email,
                onCopy: () => _copyText('Email', email),
              ),
              const SizedBox(height: 12),
              _ChannelTile(
                icon: Icons.call_outlined,
                title: 'Call Us',
                value: phone,
                onCopy: () => _copyText('Phone', phone),
              ),
              const SizedBox(height: 12),
              _ChannelTile(
                icon: Icons.location_on_outlined,
                title: 'Our Location',
                value: location,
                onCopy: () => _copyText('Location', location),
              ),
              const SizedBox(height: 16),
              ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: SizedBox(
                  height: 138,
                  width: double.infinity,
                  child: Image.asset(
                    'assets/images/shamiit_building_3d.jpg',
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: ShamiitPalette.softBg,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: ShamiitPalette.borderLight),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Registered Office',
                        style: ShamiitPalette.sans(
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                            color: ShamiitPalette.ink)),
                    const SizedBox(height: 4),
                    Text('$legalName\n$location\nMCA Registered LLP  |  LLPIN: $llpin',
                        style: ShamiitPalette.sans(
                            fontSize: 12.8,
                            color: ShamiitPalette.inkMuted,
                            height: 1.55)),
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
            color: const Color(0xFFF5F3FF),
            borderRadius: BorderRadius.circular(18),
            border:
                Border.all(color: ShamiitPalette.violet.withValues(alpha: 0.16)),
          ),
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 14,
            runSpacing: 12,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(Icons.calendar_month_rounded,
                        color: ShamiitPalette.violet),
                  ),
                  const SizedBox(width: 12),
                  Flexible(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Prefer a Meeting?',
                            style: ShamiitPalette.sans(
                                fontSize: 15.5,
                                fontWeight: FontWeight.w800,
                                color: ShamiitPalette.ink)),
                        Text('Pick a live available slot with our engineering team.',
                            style: ShamiitPalette.sans(
                                fontSize: 12.5, color: ShamiitPalette.inkMuted)),
                      ],
                    ),
                  ),
                ],
              ),
              ShamiitRouteLink(
                route: '/book-a-meeting',
                child: OutlinedButton.icon(
                  onPressed: () => context.go('/book-a-meeting'),
                  style: OutlinedButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: ShamiitPalette.ink,
                    side: const BorderSide(color: ShamiitPalette.borderLight),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12)),
                  ),
                  icon: const Icon(Icons.arrow_forward_rounded, size: 15),
                  label: const Text('Book a Meeting'),
                ),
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

class _ChannelTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String value;
  final VoidCallback onCopy;

  const _ChannelTile({
    required this.icon,
    required this.title,
    required this.value,
    required this.onCopy,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: ShamiitPalette.softBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: ShamiitPalette.borderLight),
      ),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, color: ShamiitPalette.violet, size: 19),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: ShamiitPalette.sans(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: ShamiitPalette.inkMuted)),
                Text(value,
                    style: ShamiitPalette.sans(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: ShamiitPalette.ink)),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Copy $title',
            onPressed: onCopy,
            icon: const Icon(Icons.copy_rounded,
                size: 17, color: ShamiitPalette.inkMuted),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 2. BOOK A MEETING SCREEN (/book-a-meeting)
// ---------------------------------------------------------------------------

class BookMeetingScreen extends ConsumerStatefulWidget {
  final String? initialPurpose;
  final String? initialProduct;
  final String? initialCategory;
  final String? initialNotes;

  const BookMeetingScreen({
    super.key,
    this.initialPurpose,
    this.initialProduct,
    this.initialCategory,
    this.initialNotes,
  });

  @override
  ConsumerState<BookMeetingScreen> createState() => _BookMeetingScreenState();
}

class _BookMeetingScreenState extends ConsumerState<BookMeetingScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _companyCtrl = TextEditingController();
  final _notesCtrl = TextEditingController();

  bool _loadingAvail = true;
  bool _submitting = false;
  bool _prefillApplied = false;
  String? _errorMsg;
  String? _bookedRef;
  String? _bookedSummary;

  String _timezone = 'Asia/Kolkata';
  String _timezoneLabel = 'IST';
  String _platform = 'Google Meet / Zoom';
  List<String> _purposes = const [
    'Custom Software Discussion',
    'AI Agents & Automation',
    'EduSHAMIIT B2B Partnership',
    'Product Demo',
    'General Consultation',
  ];
  String _selectedPurpose = 'Custom Software Discussion';

  Set<String> _availableDates = {};
  DateTime _visibleMonth = DateTime(DateTime.now().year, DateTime.now().month);
  String? _selectedDate; // YYYY-MM-DD
  List<Map<String, dynamic>> _slots = [];
  String? _selectedSlot;

  @override
  void initState() {
    super.initState();
    _applyPrefillParams(
      purpose: widget.initialPurpose,
      product: widget.initialProduct,
      category: widget.initialCategory,
      notes: widget.initialNotes,
    );
    _loadAvailability();
    SystemLookupService.instance
        .getLabels('BOOKING_PURPOSE_PUBLIC', isPublic: true, fallback: _purposes)
        .then((opts) {
      if (!mounted || opts.isEmpty) return;
      setState(() {
        _purposes = opts;
        if (!_purposes.contains(_selectedPurpose)) _selectedPurpose = _purposes.first;
      });
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_prefillApplied) {
      Map<String, String> qp = Uri.base.queryParameters;
      try {
        final routerQp = GoRouterState.of(context).uri.queryParameters;
        if (routerQp.isNotEmpty) qp = routerQp;
      } catch (_) {}
      _applyPrefillParams(
        purpose: widget.initialPurpose ?? qp['purpose'],
        product: widget.initialProduct ?? qp['product'],
        category: widget.initialCategory ?? qp['category'],
        notes: widget.initialNotes ?? qp['notes'] ?? qp['topic'],
      );
    }
  }

  void _applyPrefillParams({
    String? purpose,
    String? product,
    String? category,
    String? notes,
  }) {
    final pPurpose = (purpose ?? '').trim();
    final pProd = (product ?? '').trim();
    final pCat = (category ?? '').trim();
    final pNotes = (notes ?? '').trim();

    if (pPurpose.isEmpty && pProd.isEmpty && pNotes.isEmpty) return;
    _prefillApplied = true;

    String desiredPurpose = pPurpose;
    if (desiredPurpose.isEmpty && pProd.isNotEmpty) {
      desiredPurpose = 'Product Demo';
    } else if (desiredPurpose.toLowerCase().contains('demo')) {
      desiredPurpose = 'Product Demo';
    }
    if (desiredPurpose.isNotEmpty) {
      final matched = _purposes.cast<String?>().firstWhere(
            (e) => e?.toLowerCase() == desiredPurpose.toLowerCase(),
            orElse: () => null,
          );
      if (matched != null) {
        _selectedPurpose = matched;
      } else {
        _purposes = [desiredPurpose, ..._purposes];
        _selectedPurpose = desiredPurpose;
      }
    }

    if (_notesCtrl.text.trim().isEmpty) {
      if (pNotes.isNotEmpty) {
        _notesCtrl.text = pNotes;
      } else if (pProd.isNotEmpty) {
        final catPart = pCat.isNotEmpty ? ' ($pCat)' : '';
        _notesCtrl.text =
            'Requesting a live product demo of $pProd$catPart. Please walk us through core capabilities, onboarding workflow, and deployment options.';
      } else if (desiredPurpose == 'Product Demo') {
        _notesCtrl.text =
            'Requesting a live product demo and walkthrough of features, implementation timeline, and pricing.';
      }
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _emailCtrl.dispose();
    _phoneCtrl.dispose();
    _companyCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadAvailability({String? dateStr}) async {
    setState(() {
      _loadingAvail = true;
      _errorMsg = null;
    });
    try {
      final query = dateStr != null ? '?date=$dateStr' : '';
      final res = await MasterApiService()
          .get('/api/public/website/meeting-availability$query');
      final d = res['data'] as Map<String, dynamic>? ?? {};
      final datesRaw = (d['available_dates'] as List<dynamic>? ?? [])
          .map((e) => '$e')
          .toSet();
      final purposesRaw = (d['purposes'] as List<dynamic>? ?? [])
          .map((e) => '$e')
          .where((e) => e.isNotEmpty)
          .toList();
      final slotsRaw = (d['slots'] as List<dynamic>? ?? [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      final chosen = '${d['selected_date'] ?? ''}';
      final firstFreeSlot = slotsRaw
          .cast<Map<String, dynamic>?>()
          .firstWhere((s) => s?['available'] == true, orElse: () => null)?['slot'];

      if (!mounted) return;
      setState(() {
        _timezone = '${d['timezone'] ?? 'Asia/Kolkata'}';
        _timezoneLabel = '${d['timezone_label'] ?? 'IST'}';
        _platform = '${d['platform'] ?? 'Google Meet / Zoom'}';
        if (purposesRaw.isNotEmpty) {
          final merged = List<String>.from(purposesRaw);
          if (_selectedPurpose.isNotEmpty &&
              !merged.any((e) => e.toLowerCase() == _selectedPurpose.toLowerCase())) {
            merged.add(_selectedPurpose);
          }
          _purposes = merged;
          final matched = _purposes.cast<String?>().firstWhere(
                (e) => e?.toLowerCase() == _selectedPurpose.toLowerCase(),
                orElse: () => null,
              );
          _selectedPurpose = matched ?? _purposes.first;
        }
        _availableDates = datesRaw;
        _selectedDate = chosen.isNotEmpty ? chosen : (datesRaw.isNotEmpty ? datesRaw.first : null);
        if (_selectedDate != null) {
          final parsed = DateTime.tryParse(_selectedDate!);
          if (parsed != null) {
            _visibleMonth = DateTime(parsed.year, parsed.month);
          }
        }
        _slots = slotsRaw;
        _selectedSlot = firstFreeSlot?.toString();
        _loadingAvail = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loadingAvail = false;
        _errorMsg = 'Unable to load live calendar availability. Please try again.';
      });
    }
  }

  Future<void> _book() async {
    if (_submitting) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;
    if (_selectedDate == null || _selectedSlot == null) {
      setState(() => _errorMsg = 'Please choose an available date and time slot.');
      return;
    }

    setState(() {
      _submitting = true;
      _errorMsg = null;
    });
    try {
      final res = await MasterApiService().post('/api/public/website/book-meeting', {
        'full_name': _nameCtrl.text.trim(),
        'email': _emailCtrl.text.trim(),
        'phone': _phoneCtrl.text.trim(),
        'company_name': _companyCtrl.text.trim(),
        'meeting_purpose': _selectedPurpose,
        'discussion_notes': _notesCtrl.text.trim(),
        'booking_date': _selectedDate,
        'time_slot': _selectedSlot,
        'timezone': _timezone,
      });
      final d = res['data'] as Map<String, dynamic>? ?? {};
      if (!mounted) return;
      final ref = '${d['reference_number'] ?? 'SHM-MTG'}';
      final bookedDate = _selectedDate;
      final bookedSlot = _selectedSlot;
      final bookedEmail = _emailCtrl.text.trim();
      _formKey.currentState?.reset();
      _nameCtrl.clear();
      _emailCtrl.clear();
      _phoneCtrl.clear();
      _companyCtrl.clear();
      _notesCtrl.clear();
      setState(() {
        _bookedRef = ref;
        _bookedSummary =
            'Confirmed for $bookedDate at $bookedSlot ($_timezoneLabel). '
            'Our team will connect with you soon'
            '${bookedEmail.isNotEmpty ? ' and a confirmation email has been sent to $bookedEmail.' : '.'}';
        _selectedSlot = null;
        _submitting = false;
      });
      showPlatformToast(
        context,
        'Meeting confirmed ($ref)! Our team will connect with you soon.',
      );
      await _loadAvailability(dateStr: bookedDate);
    } on MasterApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _errorMsg = e.statusCode == 409
            ? 'That time slot was just booked by someone else. Please select another available slot.'
            : e.message;
      });
      await _loadAvailability(dateStr: _selectedDate);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _errorMsg = 'Could not confirm your meeting booking. Please retry.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(publicWebsiteProvider);
    final rawBookPage = data.page('book-meeting');
    final page = rawBookPage.isNotEmpty ? rawBookPage : data.page('book-a-meeting');
    final w = MediaQuery.sizeOf(context).width;
    final isWide = w >= 1060;

    return ShamiitPublicScaffold(
      activeNav: 'contact',
      pageKey: 'book-meeting',
      showCtaBanner: false,
      child: Column(
        children: [
          ShamiitInnerHero(
            breadcrumbs: const [
              ('Home', '/'),
              ('Contact', '/contact'),
              ('Book a Meeting', '/book-a-meeting'),
            ],
            title: '${page['hero_title'] ?? 'Book a'}',
            highlight: '${page['hero_highlight'] ?? 'Meeting'}',
            subtitle:
                '${page['hero_subtitle'] ?? 'Schedule a live consultation with our engineering team on an available slot to discuss your goals, product or roadmap.'}',
            primaryLabel: 'Start a Project Intake',
            primaryRoute: '/start-a-project',
            onPrimary: () => shamiitSmartNavigate(context, '/start-a-project'),
            secondaryLabel: 'General Contact',
            secondaryRoute: '/contact',
            onSecondary: () => shamiitSmartNavigate(context, '/contact'),
            heroImageAsset: 'assets/images/hero_booking_3d.jpg',
            stripItems: const [
              (Icons.calendar_today_outlined, 'Choose a Time', 'Live availability synced from database.'),
              (Icons.groups_outlined, 'Meet Our Experts', 'Direct technical & solution guidance.'),
              (Icons.bolt_rounded, 'Plan the Next Steps', 'Explore architecture, timelines and scope.'),
            ],
          ),

          Container(
            width: double.infinity,
            color: ShamiitPalette.softBg,
            padding: EdgeInsets.symmetric(horizontal: isWide ? 40 : 18, vertical: 48),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1320),
                child: isWide
                    ? Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(flex: 3, child: _whyColumn()),
                          const SizedBox(width: 20),
                          Expanded(flex: 5, child: _detailsFormCard()),
                          const SizedBox(width: 20),
                          Expanded(flex: 5, child: _calendarCard()),
                        ],
                      )
                    : Column(
                        children: [
                          _detailsFormCard(),
                          const SizedBox(height: 18),
                          _calendarCard(),
                          const SizedBox(height: 18),
                          _whyColumn(),
                        ],
                      ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _whyColumn() {
    const items = [
      (Icons.track_changes_rounded, 'Requirement Discussion', 'Share your goals, workflows and pain points.'),
      (Icons.lightbulb_outline_rounded, 'Expert Consultation', 'Get realistic architectural and product insights.'),
      (Icons.layers_outlined, 'Solution Planning', 'Evaluate web, mobile, AI & cloud options.'),
      (Icons.rocket_launch_outlined, 'Project Roadmap', 'Align on realistic phases and execution steps.'),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(18),
          child: Container(
            height: 160,
            width: double.infinity,
            color: ShamiitPalette.navy,
            child: Image.asset('assets/images/shamiit_building_3d.jpg',
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => const SizedBox.shrink()),
          ),
        ),
        const SizedBox(height: 18),
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text('Why Schedule a ',
                style: ShamiitPalette.serif(fontSize: 22, color: ShamiitPalette.ink)),
            GradientText('Meeting?',
                gradient: ShamiitPalette.textDarkGradient,
                style: ShamiitPalette.serif(
                    fontSize: 22, fontStyle: FontStyle.italic)),
          ],
        ),
        const SizedBox(height: 12),
        ...items.map((it) => Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: ShamiitPalette.borderLight),
              ),
              child: Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: ShamiitPalette.violet.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(it.$1, size: 18, color: ShamiitPalette.violet),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(it.$2,
                            style: ShamiitPalette.sans(
                                fontSize: 13.5, fontWeight: FontWeight.w700)),
                        Text(it.$3,
                            style: ShamiitPalette.sans(
                                fontSize: 12, color: ShamiitPalette.inkMuted)),
                      ],
                    ),
                  ),
                ],
              ),
            )),
      ],
    );
  }

  Widget _detailsFormCard() {
    return Container(
      padding: const EdgeInsets.all(24),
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
                Text('Meeting ',
                    style: ShamiitPalette.serif(
                        fontSize: 26, color: ShamiitPalette.ink)),
                GradientText('Details',
                    gradient: ShamiitPalette.textDarkGradient,
                    style: ShamiitPalette.serif(
                        fontSize: 26, fontStyle: FontStyle.italic)),
              ],
            ),
            const SizedBox(height: 4),
            Text('Help us prepare for a productive technical discussion.',
                style: ShamiitPalette.sans(
                    fontSize: 13, color: ShamiitPalette.inkMuted)),
            const SizedBox(height: 18),

            if (_bookedRef != null)
              Container(
                width: double.infinity,
                margin: const EdgeInsets.only(bottom: 16),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: const Color(0xFFECFDF5),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0xFF16A34A).withValues(alpha: 0.35)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Meeting Confirmed! Ref: $_bookedRef',
                        style: ShamiitPalette.sans(
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                            color: const Color(0xFF15803D))),
                    const SizedBox(height: 4),
                    Text(
                      _bookedSummary ??
                          'Our team will connect with you soon. Confirmation details have been sent via email.',
                      style: ShamiitPalette.sans(
                          fontSize: 12.5, color: const Color(0xFF166534)),
                    ),
                  ],
                ),
              ),

            if (_errorMsg != null)
              Container(
                width: double.infinity,
                margin: const EdgeInsets.only(bottom: 14),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFFEF2F2),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(_errorMsg!,
                    style: ShamiitPalette.sans(
                        fontSize: 12.5, color: const Color(0xFFB91C1C))),
              ),

            TextFormField(
              controller: _nameCtrl,
              decoration: _dec('Full Name *', 'Enter your full name',
                  Icons.person_outline_rounded),
              validator: (v) => (v == null || v.trim().length < 2)
                  ? 'Full name is required'
                  : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _emailCtrl,
              keyboardType: TextInputType.emailAddress,
              decoration: _dec('Email Address *', 'Enter your email address',
                  Icons.email_outlined),
              validator: (v) =>
                  (v == null || !v.contains('@') || !v.contains('.'))
                      ? 'Valid email required'
                      : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _phoneCtrl,
              keyboardType: TextInputType.phone,
              decoration: _dec('Phone Number', 'Enter your phone number',
                  Icons.phone_outlined),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _companyCtrl,
              decoration: _dec('Company / Organization',
                  'Your company or organization', Icons.apartment_outlined),
            ),
            const SizedBox(height: 12),
            Text('Meeting Purpose *',
                style: ShamiitPalette.sans(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: ShamiitPalette.inkMuted)),
            const SizedBox(height: 6),
            AppSearchableDropdownFormField<String>.fromMenuItems(
              initialValue: _selectedPurpose,
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.layers_outlined,
                    size: 18, color: ShamiitPalette.violet),
                filled: true,
                fillColor: ShamiitPalette.softBg,
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(color: ShamiitPalette.borderLight),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(color: ShamiitPalette.borderLight),
                ),
              ),
              items: _purposes
                  .map((p) => DropdownMenuItem(value: p, child: Text(p)))
                  .toList(),
              onChanged: (v) {
                if (v != null) setState(() => _selectedPurpose = v);
              },
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _notesCtrl,
              maxLines: 4,
              maxLength: 500,
              decoration: _dec(
                'What would you like to discuss? *',
                'Tell us about your idea, project or requirement...',
                Icons.edit_note_rounded,
              ),
              validator: (v) => (v == null || v.trim().length < 5)
                  ? 'Please enter brief discussion notes'
                  : null,
            ),
          ],
        ),
      ),
    );
  }

  Widget _calendarCard() {
    final monthTitle = DateFormat('MMMM yyyy').format(_visibleMonth);
    final daysInMonth =
        DateUtils.getDaysInMonth(_visibleMonth.year, _visibleMonth.month);
    final firstWeekday =
        DateTime(_visibleMonth.year, _visibleMonth.month, 1).weekday; // Mon=1..Sun=7
    final leadingBlanks = firstWeekday % 7; // Sun=0, Mon=1..Sat=6

    return Container(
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
              Text('Select ',
                  style: ShamiitPalette.serif(
                      fontSize: 26, color: ShamiitPalette.ink)),
              GradientText('Date & Time',
                  gradient: ShamiitPalette.textDarkGradient,
                  style: ShamiitPalette.serif(
                      fontSize: 26, fontStyle: FontStyle.italic)),
            ],
          ),
          const SizedBox(height: 4),
          Text('Real-time available dates and time slots ($_timezoneLabel).',
              style: ShamiitPalette.sans(
                  fontSize: 13, color: ShamiitPalette.inkMuted)),
          const SizedBox(height: 16),

          if (_loadingAvail && _availableDates.isEmpty)
            const Padding(
              padding: EdgeInsets.all(28),
              child: Center(child: CircularProgressIndicator()),
            )
          else ...[
            // Live Month Calendar Header
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: ShamiitPalette.softBg,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: ShamiitPalette.borderLight),
              ),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      IconButton(
                        tooltip: 'Previous Month',
                        onPressed: () => setState(() {
                          _visibleMonth = DateTime(
                              _visibleMonth.year, _visibleMonth.month - 1);
                        }),
                        icon: const Icon(Icons.chevron_left_rounded),
                      ),
                      Text(monthTitle,
                          style: ShamiitPalette.sans(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w800,
                              color: ShamiitPalette.ink)),
                      IconButton(
                        tooltip: 'Next Month',
                        onPressed: () => setState(() {
                          _visibleMonth = DateTime(
                              _visibleMonth.year, _visibleMonth.month + 1);
                        }),
                        icon: const Icon(Icons.chevron_right_rounded),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: const ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat']
                        .map((d) => SizedBox(
                              width: 34,
                              child: Center(
                                child: Text(d,
                                    style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w700,
                                        color: ShamiitPalette.inkMuted)),
                              ),
                            ))
                        .toList(),
                  ),
                  const SizedBox(height: 8),
                  GridView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: leadingBlanks + daysInMonth,
                    gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 7,
                      mainAxisSpacing: 4,
                      crossAxisSpacing: 4,
                    ),
                    itemBuilder: (_, idx) {
                      if (idx < leadingBlanks) return const SizedBox.shrink();
                      final dayNum = idx - leadingBlanks + 1;
                      final dt = DateTime(
                          _visibleMonth.year, _visibleMonth.month, dayNum);
                      final ds = DateFormat('yyyy-MM-dd').format(dt);
                      final isAvail = _availableDates.contains(ds);
                      final isSel = _selectedDate == ds;
                      return InkWell(
                        borderRadius: BorderRadius.circular(10),
                        onTap: isAvail ? () => _loadAvailability(dateStr: ds) : null,
                        child: Container(
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: isSel
                                ? ShamiitPalette.violet
                                : (isAvail ? Colors.white : Colors.transparent),
                            borderRadius: BorderRadius.circular(10),
                            border: isAvail && !isSel
                                ? Border.all(
                                    color: ShamiitPalette.violet
                                        .withValues(alpha: 0.25))
                                : null,
                          ),
                          child: Text(
                            '$dayNum',
                            style: ShamiitPalette.sans(
                              fontSize: 12.5,
                              fontWeight: isSel || isAvail
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                              color: isSel
                                  ? Colors.white
                                  : (isAvail
                                      ? ShamiitPalette.ink
                                      : ShamiitPalette.inkMuted
                                          .withValues(alpha: 0.4)),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),

            const SizedBox(height: 16),
            Row(
              children: [
                const Icon(Icons.access_time_rounded,
                    size: 16, color: ShamiitPalette.violet),
                const SizedBox(width: 6),
                Text(
                  'Available Time ($_timezoneLabel)${_selectedDate != null ? ' • $_selectedDate' : ''}',
                  style: ShamiitPalette.sans(
                      fontSize: 13.5, fontWeight: FontWeight.w700),
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (_slots.isEmpty)
              Text('No open slots for the selected date.',
                  style: ShamiitPalette.sans(
                      fontSize: 12.8, color: ShamiitPalette.inkMuted))
            else
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: _slots.map((s) {
                  final slot = '${s['slot'] ?? ''}';
                  final avail = s['available'] == true;
                  final selected = _selectedSlot == slot;
                  return InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: avail
                        ? () => setState(() => _selectedSlot = slot)
                        : null,
                    child: Container(
                      width: 102,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 10),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: selected
                            ? ShamiitPalette.violet
                            : (avail
                                ? ShamiitPalette.softBg
                                : const Color(0xFFF1F5F9)),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: selected
                              ? ShamiitPalette.violet
                              : ShamiitPalette.borderLight,
                        ),
                      ),
                      child: Text(
                        slot,
                        style: ShamiitPalette.sans(
                          fontSize: 12.2,
                          fontWeight: FontWeight.w700,
                          color: selected
                              ? Colors.white
                              : (avail
                                  ? ShamiitPalette.ink
                                  : ShamiitPalette.inkMuted
                                      .withValues(alpha: 0.45)),
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),

            const SizedBox(height: 16),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFFF5F3FF),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                children: [
                  const Icon(Icons.videocam_outlined,
                      color: ShamiitPalette.violet),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Meeting will be via $_platform',
                            style: ShamiitPalette.sans(
                                fontSize: 13, fontWeight: FontWeight.w700)),
                        Text('Confirmation details will be emailed right after booking.',
                            style: ShamiitPalette.sans(
                                fontSize: 11.8, color: ShamiitPalette.inkMuted)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: ShamiitGradientButton(
                label: _submitting ? 'Confirming...' : 'Confirm Meeting',
                icon: Icons.calendar_month_rounded,
                gradient: const LinearGradient(
                    colors: [Color(0xFF7C3AED), Color(0xFF853BFF)]),
                onPressed: _book,
              ),
            ),
          ],
        ],
      ),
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
