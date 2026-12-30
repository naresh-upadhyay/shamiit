import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../widgets/shamiit_design_tokens.dart';
import '../widgets/shamiit_public_scaffold.dart';
import 'partner_onboarding_state.dart';

/// Screen 1 — Public EduSHAMIIT Partner Program (`/partner-program`)
class PublicPartnerProgramScreen extends StatefulWidget {
  const PublicPartnerProgramScreen({super.key});

  @override
  State<PublicPartnerProgramScreen> createState() =>
      _PublicPartnerProgramScreenState();
}

class _PublicPartnerProgramScreenState
    extends State<PublicPartnerProgramScreen> {
  final _sess = PartnerOnboardingSession.instance;
  bool _loading = true;
  int? _openFaq;
  String _marketRegion = 'india';
  String _selectedCountryFilter = 'all';

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    await _sess.ensureLoaded();
    if (mounted) setState(() => _loading = false);
  }

  void _startWithPlan(String? planCode) async {
    if (planCode != null && planCode.isNotEmpty) {
      await _sess.setPreselectedPlanCode(planCode);
    }
    if (!mounted) return;
    context.go(
      '/partner/onboarding/personal-details'
      '${planCode != null ? '?plan=${Uri.encodeComponent(planCode)}' : ''}',
    );
  }

  static const _benefits = [
    (
      Icons.verified_rounded,
      'Exclusive Sales Territories',
      'Lock dedicated districts, pincodes, or international regions with database-backed conflict protection.'
    ),
    (
      Icons.trending_up_rounded,
      'Recurring Revenue Share',
      'Earn recurring software commissions on every school & institutional deployment plus setup margins.'
    ),
    (
      Icons.security_rounded,
      'White-Label Cloud Portal',
      'Operate on your custom domain with full institution isolation, centralized billing, and branded experience.'
    ),
    (
      Icons.school_rounded,
      'Partner Academy & Support',
      'Receive sales playbooks, deployment certification, and priority L2/L3 engineering escalation.'
    ),
  ];

  static const _opportunities = [
    (
      'Individual EdTech Consultants',
      'Education advisors, school mentors, and independent SaaS sales specialists onboarding K-12 & coaching networks.',
      'Flexible Financing or Self-Funded'
    ),
    (
      'Registered IT & Systems Partners',
      'Software agencies, hardware vendors, and EdTech distributors building recurring regional institutional portfolios.',
      'Dedicated Territory & Priority SLA'
    ),
    (
      'Enterprise Multi-City Alliances',
      'Large education groups or multi-state channel partners managing 100+ schools with co-branded enablement.',
      'Custom Territory Surcharge & Co-Marketing'
    ),
  ];

  static const _processSteps = [
    ('01', 'KYC & OTP Verification',
        'Complete Individual or Business registration with email & mobile OTP plus masked PAN/Aadhaar/GSTIN verification.'),
    ('02', 'Financial Profile & Track',
        'Share income/turnover details and select either Self-Funded instant checkout or Partner Financing Loan review.'),
    ('03', 'Territory & Plan Selection',
        'Check real-time availability for dedicated India/International territories and compare Starter, Premium, and Advance plans.'),
    ('04', 'Activation & Portal Launch',
        'Activate automatically on verified payment or Finance loan approval with instant Partner ID, License Key & Portal access.'),
  ];

  static const _defaultFaqs = [
    (
      'Who can apply to become an EduSHAMIIT ERP Partner?',
      'Both Individual consultants/entrepreneurs and registered Business entities (Proprietorship, LLP, Private Limited, Trusts) with education network access can apply.'
    ),
    (
      'How do Dedicated Sales Territories work?',
      'If you opt for a dedicated territory, we validate your pincode, district, or international city in real time against our active partner registry to avoid channel overlap.'
    ),
    (
      'What happens if I choose the Partner Loan / Financing option?',
      'Instead of immediate payment, your application submits cleanly to our Finance Desk for credit verification and optional document upload. You can track real-time milestones online.'
    ),
    (
      'When does my Partner Portal & License become active?',
      'Self-funded accounts activate immediately once Razorpay/UPI payment verification settles cleanly on the server. Loan applicants activate once Finance approves the application.'
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.of(context).size.width;
    final isMobile = w < 700;
    final plans = _sess.plans;
    final rawFaqs = (_sess.programData['faqs'] as List?) ?? [];
    final faqs = rawFaqs.isNotEmpty
        ? rawFaqs
            .whereType<Map>()
            .map((m) => ('${m['question'] ?? m['q'] ?? ''}', '${m['answer'] ?? m['a'] ?? ''}'))
            .toList()
        : _defaultFaqs;

    return ShamiitPublicScaffold(
      activeNav: 'products',
      pageKey: 'partner_program',
      bannerTitle: 'Ready to scale EduSHAMIIT ERP ',
      bannerHighlight: 'in your territory?',
      bannerSub:
          'Complete digital onboarding in under 10 minutes or resume your saved partner application anytime.',
      bannerButtonLabel: 'Start Partner Onboarding',
      bannerButtonRoute: '/partner/onboarding/personal-details',
      child: Column(
        children: [
          // 1. Futuristic Hero Section
          Container(
            width: double.infinity,
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  ShamiitPalette.navy,
                  ShamiitPalette.navyCard,
                  Color(0xFF19123B),
                ],
              ),
            ),
            padding: EdgeInsets.symmetric(
              horizontal: isMobile ? 18 : 36,
              vertical: isMobile ? 42 : 70,
            ),
            child: Center(
              child: Container(
                constraints: const BoxConstraints(maxWidth: 1200),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(
                        color: ShamiitPalette.violet.withValues(alpha: 0.2),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                            color: ShamiitPalette.cyan.withValues(alpha: 0.45)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.auto_awesome,
                              size: 14, color: ShamiitPalette.cyan),
                          const SizedBox(width: 8),
                          Text(
                            'EDUSHAMIIT ERP AUTHORIZED PARTNER PROGRAM',
                            style: ShamiitPalette.sans(
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              color: ShamiitPalette.cyan,
                              letterSpacing: 1.0,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 18),
                    Text(
                      'Build a Recurring EdTech Business\nwith EduSHAMIIT ERP.',
                      style: ShamiitPalette.serif(
                        fontSize: isMobile ? 32 : 48,
                        color: Colors.white,
                        height: 1.12,
                      ),
                    ),
                    const SizedBox(height: 14),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 740),
                      child: Text(
                        'Partner with Shami Innovation & Technologies LLP to deploy enterprise school, coaching, and multi-campus ERP clouds across India and International markets with exclusive zone allocation, transparent partner pricing, and instant activation.',
                        style: ShamiitPalette.sans(
                          fontSize: isMobile ? 14.5 : 17,
                          color: Colors.white70,
                          height: 1.6,
                        ),
                      ),
                    ),
                    const SizedBox(height: 28),
                    Wrap(
                      spacing: 14,
                      runSpacing: 12,
                      children: [
                        ShamiitGradientButton(
                          label: _sess.applicationId != null
                              ? 'Resume Partner Onboarding'
                              : 'Start Partner Onboarding',
                          route: '/partner/onboarding/personal-details',
                          onPressed: () => _startWithPlan(null),
                        ),
                        OutlinedButton.icon(
                          onPressed: () => shamiitSmartNavigate(
                            context,
                            '/edushamiit-features',
                          ),
                          icon: const Icon(Icons.grid_view_rounded, size: 18),
                          label: const Text('Explore ERP Features'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.white,
                            side: BorderSide(
                                color: Colors.white.withValues(alpha: 0.3)),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 20, vertical: 16),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12)),
                          ),
                        ),
                        OutlinedButton.icon(
                          onPressed: () => shamiitSmartNavigate(
                            context,
                            '/partner/application/track',
                          ),
                          icon: const Icon(Icons.track_changes_rounded,
                              size: 18),
                          label: const Text('Track Application Status'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.white,
                            side: BorderSide(
                                color: Colors.white.withValues(alpha: 0.3)),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 20, vertical: 16),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12)),
                          ),
                        ),
                        TextButton.icon(
                          onPressed: () =>
                              shamiitSmartNavigate(context, '/activate-partner'),
                          icon: const Icon(Icons.verified_user_outlined, size: 18),
                          label: const Text('Activate Partner'),
                          style: TextButton.styleFrom(
                            foregroundColor: ShamiitPalette.cyan,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 16, vertical: 16),
                          ),
                        ),
                        TextButton.icon(
                          onPressed: () => shamiitSmartNavigate(
                              context, '/partner/activate'),
                          icon: const Icon(Icons.vpn_key_outlined, size: 18),
                          label: const Text('Verify Invitation Token'),
                          style: TextButton.styleFrom(
                            foregroundColor: Colors.white70,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 16, vertical: 16),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),

          // 2. Partner Benefits Section
          Container(
            color: ShamiitPalette.softBg,
            padding: EdgeInsets.symmetric(
                horizontal: isMobile ? 16 : 36, vertical: 52),
            child: Center(
              child: Container(
                constraints: const BoxConstraints(maxWidth: 1200),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'WHY PARTNER WITH EDUSHAMIIT',
                      style: ShamiitPalette.sans(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: ShamiitPalette.violet,
                        letterSpacing: 1.2,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Enterprise Advantages Built for Channel Growth',
                      style: ShamiitPalette.serif(
                        fontSize: isMobile ? 26 : 34,
                        color: ShamiitPalette.ink,
                      ),
                    ),
                    const SizedBox(height: 24),
                    Wrap(
                      spacing: 18,
                      runSpacing: 18,
                      children: _benefits
                          .map(
                            (b) => SizedBox(
                              width: isMobile ? double.infinity : 276,
                              child: Container(
                                padding: const EdgeInsets.all(22),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(
                                      color: ShamiitPalette.borderLight),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.all(10),
                                      decoration: BoxDecoration(
                                        color: ShamiitPalette.violet
                                            .withValues(alpha: 0.1),
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                      child: Icon(b.$1,
                                          color: ShamiitPalette.violet,
                                          size: 24),
                                    ),
                                    const SizedBox(height: 14),
                                    Text(
                                      b.$2,
                                      style: ShamiitPalette.sans(
                                        fontSize: 16,
                                        fontWeight: FontWeight.w800,
                                        color: ShamiitPalette.ink,
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    Text(
                                      b.$3,
                                      style: ShamiitPalette.sans(
                                        fontSize: 13.5,
                                        color: ShamiitPalette.inkMuted,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          )
                          .toList(),
                    ),
                  ],
                ),
              ),
            ),
          ),

          // 3. Dynamic Database Yearly Plans & Discount Showcase (No Monetary Amounts on Public Page)
          Container(
            color: ShamiitPalette.navyDeep,
            padding: EdgeInsets.symmetric(
                horizontal: isMobile ? 16 : 36, vertical: 56),
            child: Center(
              child: Container(
                constraints: const BoxConstraints(maxWidth: 1200),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'YEARLY PARTNER PLANS & EXCLUSIVE DISCOUNTS',
                      style: ShamiitPalette.sans(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: ShamiitPalette.cyan,
                        letterSpacing: 1.2,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Select Your Market & Users Capacity',
                      style: ShamiitPalette.serif(
                        fontSize: isMobile ? 26 : 34,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Annual-only B2B partner licenses with transparent volume discounts based on users capacity. Exact pricing & coupon checkout unlock during Step 3 of Onboarding.',
                      style: ShamiitPalette.sans(
                          fontSize: 14, color: Colors.white70),
                    ),
                    const SizedBox(height: 20),
                    Wrap(
                      spacing: 12,
                      runSpacing: 12,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Container(
                          padding: const EdgeInsets.all(4),
                          decoration: BoxDecoration(
                            color: ShamiitPalette.navyCard,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                                color: Colors.white.withValues(alpha: 0.14)),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              for (final m in const [
                                ('india', 'India Market (Yearly)'),
                                ('international', 'International Market (Yearly)'),
                              ])
                                InkWell(
                                  onTap: () => setState(() {
                                    _marketRegion = m.$1;
                                    _selectedCountryFilter = 'all';
                                  }),
                                  borderRadius: BorderRadius.circular(9),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 16, vertical: 9),
                                    decoration: BoxDecoration(
                                      gradient: _marketRegion == m.$1
                                          ? ShamiitPalette.brandGradient
                                          : null,
                                      borderRadius: BorderRadius.circular(9),
                                    ),
                                    child: Text(
                                      m.$2,
                                      style: ShamiitPalette.sans(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                        color: _marketRegion == m.$1
                                            ? Colors.white
                                            : Colors.white70,
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        if (_marketRegion == 'international') ...[
                          Builder(builder: (_) {
                            final intlCountries = plans
                                .where((p) => '${p['country_name'] ?? ''}'.trim().isNotEmpty)
                                .map((p) => '${p['country_name']}'.trim())
                                .toSet()
                                .toList();
                            if (intlCountries.isEmpty) return const SizedBox.shrink();
                            return Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                for (final cName in ['all', ...intlCountries])
                                  ChoiceChip(
                                    selected: _selectedCountryFilter == cName,
                                    label: Text(cName == 'all' ? 'All Countries / USD' : cName),
                                    selectedColor: ShamiitPalette.cyan,
                                    backgroundColor: ShamiitPalette.navyCard,
                                    labelStyle: TextStyle(
                                      color: _selectedCountryFilter == cName ? Colors.black : Colors.white,
                                      fontWeight: FontWeight.w700,
                                      fontSize: 12,
                                    ),
                                    onSelected: (_) => setState(() => _selectedCountryFilter = cName),
                                  ),
                              ],
                            );
                          }),
                        ],
                      ],
                    ),
                    const SizedBox(height: 28),
                    if (_loading)
                      const Center(
                        child: Padding(
                          padding: EdgeInsets.all(32),
                          child: CircularProgressIndicator(),
                        ),
                      )
                    else
                      Builder(builder: (_) {
                        final visiblePlans = plans.where((p) {
                          final mr = '${p['market_region'] ?? 'all'}'.toLowerCase();
                          if (mr != 'all' && mr != _marketRegion) return false;
                          if (_marketRegion == 'international' && _selectedCountryFilter != 'all') {
                            final cName = '${p['country_name'] ?? ''}'.trim();
                            if (cName.isNotEmpty && cName != _selectedCountryFilter) return false;
                          }
                          return true;
                        }).toList();
                        return Wrap(
                          spacing: 20,
                          runSpacing: 20,
                          children: visiblePlans.map((p) {
                          final rec = p['is_recommended'] == true;
                          final benefits = ((p['benefits'] as List?) ?? [])
                              .map((e) => e.toString())
                              .toList();
                          final maxInst = p['max_institutes'];
                          final hasInst = maxInst is num && maxInst > 0;
                          final revRaw = p['revenue_share_pct'];
                          final hasRev = revRaw is num && revRaw > 0;
                          final discRaw = _marketRegion == 'international'
                              ? (p['international_discount_pct'] ??
                                  p['discount_percent'] ??
                                  0)
                              : (p['india_discount_pct'] ??
                                  p['discount_percent'] ??
                                  0);
                          final discPct = (discRaw is num)
                              ? discRaw.toDouble()
                              : double.tryParse('$discRaw') ?? 0.0;
                          final uCount = p['max_users'] ?? p['max_students'];
                          final isUnlim = p['is_unlimited_students'] == true;
                          final rawCap = '${p['capacity_label'] ?? ''}'.trim();
                          final capacityLabel = rawCap.isNotEmpty
                              ? rawCap
                              : (isUnlim
                                  ? 'Unlimited Users'
                                  : (uCount is num && uCount > 0
                                      ? 'Up to $uCount Users'
                                      : ''));
                          final countryLabel = '${p['country_name'] ?? ''}'.trim();
                          final offerTxt = '${p['offer_text'] ?? ''}'.trim();
                          final descTxt = '${p['description'] ?? ''}'.trim();
                          final discExp = '${p['discount_expires_at'] ?? ''}'.split('T').first;
                          final subParts = <String>[
                            if (capacityLabel.isNotEmpty) capacityLabel,
                            _marketRegion == 'international'
                                ? (countryLabel.isNotEmpty
                                    ? '$countryLabel (${p['currency'] ?? 'USD'}) Yearly'
                                    : 'International Yearly Plan')
                                : 'India Yearly Plan',
                          ];
                          final metaLine = <String>[
                            'Yearly License Only',
                            if (hasRev) '$revRaw% Rev Share',
                            if (hasInst) 'Up to $maxInst Institutes',
                            'Coupon Codes Supported at Onboarding',
                          ].join(' • ');
                          return SizedBox(
                            width: isMobile ? double.infinity : 370,
                            child: Container(
                              padding: const EdgeInsets.all(24),
                              decoration: BoxDecoration(
                                color: rec
                                    ? const Color(0xFF171E42)
                                    : ShamiitPalette.navyCard,
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(
                                  color: rec
                                      ? ShamiitPalette.cyan
                                      : Colors.white.withValues(alpha: 0.14),
                                  width: rec ? 2 : 1,
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          '${p['name'] ?? p['code']}',
                                          style: ShamiitPalette.sans(
                                            fontSize: 20,
                                            fontWeight: FontWeight.w800,
                                            color: Colors.white,
                                          ),
                                        ),
                                      ),
                                      if (rec)
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 10, vertical: 4),
                                          decoration: BoxDecoration(
                                            gradient:
                                                ShamiitPalette.brandGradient,
                                            borderRadius:
                                                BorderRadius.circular(999),
                                          ),
                                          child: const Text(
                                            'RECOMMENDED',
                                            style: TextStyle(
                                              color: Colors.white,
                                              fontSize: 10,
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                  if (descTxt.isNotEmpty) ...[
                                    const SizedBox(height: 8),
                                    Text(
                                      descTxt,
                                      style: ShamiitPalette.sans(
                                          fontSize: 13, color: Colors.white70),
                                    ),
                                  ],
                                  const SizedBox(height: 16),
                                  Container(
                                    width: double.infinity,
                                    padding: const EdgeInsets.all(14),
                                    decoration: BoxDecoration(
                                      color: ShamiitPalette.cyan
                                          .withValues(alpha: 0.12),
                                      borderRadius: BorderRadius.circular(14),
                                      border: Border.all(
                                          color: ShamiitPalette.cyan
                                              .withValues(alpha: 0.35)),
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          discPct > 0
                                              ? '${discPct.toStringAsFixed(0)}% OFF YEARLY'
                                              : 'SPECIAL ANNUAL OFFER',
                                          style: ShamiitPalette.serif(
                                            fontSize: 28,
                                            color: ShamiitPalette.cyan,
                                          ),
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          subParts.join(' • '),
                                          style: ShamiitPalette.sans(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w700,
                                            color: Colors.white,
                                          ),
                                        ),
                                        if (offerTxt.isNotEmpty || discExp.isNotEmpty) ...[
                                          const SizedBox(height: 2),
                                          Text(
                                            discExp.isNotEmpty
                                                ? '${offerTxt.isNotEmpty ? '$offerTxt • ' : ''}Offer ends $discExp'
                                                : offerTxt,
                                            style: ShamiitPalette.sans(
                                                fontSize: 11.5,
                                                color: Colors.white70),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                  const SizedBox(height: 10),
                                  Text(
                                    metaLine,
                                    style: ShamiitPalette.sans(
                                        fontSize: 11.5, color: Colors.white60),
                                  ),
                                  const SizedBox(height: 18),
                                  for (final b in benefits)
                                    Padding(
                                      padding: const EdgeInsets.only(bottom: 8),
                                      child: Row(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          const Icon(
                                            Icons.check_circle_rounded,
                                            size: 16,
                                            color: Color(0xFF10B981),
                                          ),
                                          const SizedBox(width: 8),
                                          Expanded(
                                            child: Text(
                                              b,
                                              style: ShamiitPalette.sans(
                                                fontSize: 13,
                                                color: Colors.white
                                                    .withValues(alpha: 0.9),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  const SizedBox(height: 16),
                                  SizedBox(
                                    width: double.infinity,
                                    child: DecoratedBox(
                                      decoration: BoxDecoration(
                                        gradient: ShamiitPalette.ctaGradient,
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                      child: ElevatedButton(
                                        onPressed: () => _startWithPlan(
                                            '${p['code'] ?? ''}'),
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor: Colors.transparent,
                                          shadowColor: Colors.transparent,
                                          foregroundColor: Colors.white,
                                          padding: const EdgeInsets.symmetric(
                                              vertical: 14),
                                        ),
                                        child: Text(
                                          'Select ${p['name'] ?? 'Plan'} →',
                                          style: const TextStyle(
                                              fontWeight: FontWeight.w700),
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        }).toList(),
                      );
                      }),
                  ],
                ),
              ),
            ),
          ),

          // 4. Partnership Opportunities & Onboarding Process
          Container(
            color: Colors.white,
            padding: EdgeInsets.symmetric(
                horizontal: isMobile ? 16 : 36, vertical: 54),
            child: Center(
              child: Container(
                constraints: const BoxConstraints(maxWidth: 1200),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'PARTNERSHIP MODELS & PROCESS',
                      style: ShamiitPalette.sans(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: ShamiitPalette.violet,
                        letterSpacing: 1.2,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Built for Individual Advisors & Institutional Resellers',
                      style: ShamiitPalette.serif(
                        fontSize: isMobile ? 26 : 32,
                        color: ShamiitPalette.ink,
                      ),
                    ),
                    const SizedBox(height: 22),
                    Wrap(
                      spacing: 18,
                      runSpacing: 18,
                      children: _opportunities
                          .map(
                            (o) => SizedBox(
                              width: isMobile ? double.infinity : 374,
                              child: Container(
                                padding: const EdgeInsets.all(22),
                                decoration: BoxDecoration(
                                  color: ShamiitPalette.softBg,
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(
                                      color: ShamiitPalette.borderLight),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      o.$1,
                                      style: ShamiitPalette.sans(
                                        fontSize: 17,
                                        fontWeight: FontWeight.w800,
                                        color: ShamiitPalette.ink,
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    Text(
                                      o.$2,
                                      style: ShamiitPalette.sans(
                                          fontSize: 13.5,
                                          color: ShamiitPalette.inkMuted),
                                    ),
                                    const SizedBox(height: 12),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 10, vertical: 5),
                                      decoration: BoxDecoration(
                                        color: ShamiitPalette.violet
                                            .withValues(alpha: 0.1),
                                        borderRadius: BorderRadius.circular(99),
                                      ),
                                      child: Text(
                                        o.$3,
                                        style: ShamiitPalette.sans(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w700,
                                          color: ShamiitPalette.violet,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          )
                          .toList(),
                    ),
                    const SizedBox(height: 44),
                    Text(
                      'How Onboarding Works in 4 Guided Steps',
                      style: ShamiitPalette.serif(
                        fontSize: isMobile ? 24 : 30,
                        color: ShamiitPalette.ink,
                      ),
                    ),
                    const SizedBox(height: 20),
                    Wrap(
                      spacing: 16,
                      runSpacing: 16,
                      children: _processSteps
                          .map(
                            (st) => SizedBox(
                              width: isMobile ? double.infinity : 278,
                              child: Container(
                                padding: const EdgeInsets.all(20),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(
                                      color: ShamiitPalette.borderLight),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      st.$1,
                                      style: ShamiitPalette.sans(
                                        fontSize: 22,
                                        fontWeight: FontWeight.w900,
                                        color: ShamiitPalette.violet,
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      st.$2,
                                      style: ShamiitPalette.sans(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w800,
                                        color: ShamiitPalette.ink,
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      st.$3,
                                      style: ShamiitPalette.sans(
                                          fontSize: 13,
                                          color: ShamiitPalette.inkMuted),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          )
                          .toList(),
                    ),
                  ],
                ),
              ),
            ),
          ),

          // 5. FAQs Section
          Container(
            color: ShamiitPalette.softBg,
            padding: EdgeInsets.symmetric(
                horizontal: isMobile ? 16 : 36, vertical: 48),
            child: Center(
              child: Container(
                constraints: const BoxConstraints(maxWidth: 960),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'FREQUENTLY ASKED QUESTIONS',
                      style: ShamiitPalette.sans(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: ShamiitPalette.violet,
                        letterSpacing: 1.2,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Everything You Need to Know Before Applying',
                      style: ShamiitPalette.serif(
                        fontSize: isMobile ? 24 : 30,
                        color: ShamiitPalette.ink,
                      ),
                    ),
                    const SizedBox(height: 20),
                    for (var i = 0; i < faqs.length; i++)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: InkWell(
                          onTap: () => setState(
                              () => _openFaq = _openFaq == i ? null : i),
                          borderRadius: BorderRadius.circular(14),
                          child: Container(
                            padding: const EdgeInsets.all(18),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(14),
                              border:
                                  Border.all(color: ShamiitPalette.borderLight),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        faqs[i].$1,
                                        style: ShamiitPalette.sans(
                                          fontSize: 15,
                                          fontWeight: FontWeight.w700,
                                          color: ShamiitPalette.ink,
                                        ),
                                      ),
                                    ),
                                    Icon(
                                      _openFaq == i
                                          ? Icons.expand_less_rounded
                                          : Icons.expand_more_rounded,
                                      color: ShamiitPalette.violet,
                                    ),
                                  ],
                                ),
                                if (_openFaq == i) ...[
                                  const SizedBox(height: 10),
                                  Text(
                                    faqs[i].$2,
                                    style: ShamiitPalette.sans(
                                      fontSize: 13.5,
                                      color: ShamiitPalette.inkMuted,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),
                    const SizedBox(height: 22),
                    Center(
                      child: ShamiitGradientButton(
                        label: 'Start Your Partner Onboarding Now',
                        route: '/partner/onboarding/personal-details',
                        onPressed: () => _startWithPlan(null),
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
