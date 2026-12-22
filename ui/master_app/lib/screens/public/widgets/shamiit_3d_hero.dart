import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'shamiit_design_tokens.dart';

/// Full-bleed midnight navy futuristic 3D hero section with interactive
/// perspective tilt stage, ambient orbital painter, and frosted capability strip.
class Shamiit3DHeroSection extends StatefulWidget {
  final Map<String, dynamic> stats;
  final Map<String, dynamic>? homePage;
  final VoidCallback onDiscussProject;
  final VoidCallback onExploreProducts;
  final VoidCallback onCompanyLogin;

  const Shamiit3DHeroSection({
    super.key,
    required this.stats,
    this.homePage,
    required this.onDiscussProject,
    required this.onExploreProducts,
    required this.onCompanyLogin,
  });

  @override
  State<Shamiit3DHeroSection> createState() => _Shamiit3DHeroSectionState();
}

class _Shamiit3DHeroSectionState extends State<Shamiit3DHeroSection>
    with SingleTickerProviderStateMixin {
  Offset _tilt = Offset.zero;
  late final AnimationController _orbitCtrl;

  @override
  void initState() {
    super.initState();
    _orbitCtrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 18),
    )..repeat();
  }

  @override
  void dispose() {
    _orbitCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final screenW = MediaQuery.sizeOf(context).width;
    final isWide = screenW >= 920;
    final isCompact = screenW < 520;
    final disableMotion = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    if (disableMotion && _orbitCtrl.isAnimating) {
      _orbitCtrl.stop();
    }

    return MouseRegion(
      onHover: (event) {
        if (!isWide || disableMotion) return;
        final box = context.findRenderObject() as RenderBox?;
        if (box == null || box.size.width <= 0 || box.size.height <= 0) return;
        final local = box.globalToLocal(event.position);
        final nx = ((local.dx / box.size.width) - 0.5) * 2;
        final ny = ((local.dy / box.size.height) - 0.5) * 2;
        setState(() => _tilt = Offset(nx.clamp(-1, 1), ny.clamp(-1, 1)));
      },
      onExit: (_) {
        if (_tilt != Offset.zero) setState(() => _tilt = Offset.zero);
      },
      child: Container(
        width: double.infinity,
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            colors: [Color(0xFF06091A), Color(0xFF080D22), Color(0xFF0B112B)],
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
          ),
        ),
        child: Stack(
          children: [
            // Subtle violet & cyan radial nebulae
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: const Alignment(0.55, -0.1),
                    radius: 0.72,
                    colors: [
                      ShamiitPalette.violet.withValues(alpha: 0.30),
                      ShamiitPalette.cyan.withValues(alpha: 0.08),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
            ),
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: const Alignment(-0.85, -0.65),
                    radius: 0.65,
                    colors: [
                      ShamiitPalette.violet.withValues(alpha: 0.22),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
            ),
            // Faint cyber grid
            Positioned.fill(
              child: CustomPaint(painter: _HeroGridPainter()),
            ),

            // Content
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1320),
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    isWide ? 40 : 18,
                    isWide ? 52 : 30,
                    isWide ? 40 : 18,
                    isWide ? 36 : 24,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (isWide)
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Expanded(flex: 10, child: _buildCopyColumn(isWide, isCompact)),
                            const SizedBox(width: 28),
                            Expanded(flex: 11, child: _build3DStage(disableMotion)),
                          ],
                        )
                      else ...[
                        _buildCopyColumn(isWide, isCompact),
                        const SizedBox(height: 26),
                        _build3DStage(disableMotion),
                      ],
                      SizedBox(height: isWide ? 34 : 24),
                      _buildCapabilityStrip(isWide),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCopyColumn(bool isWide, bool isCompact) {
    final hp = widget.homePage;
    String pStr(String k, String fallback) {
      final v = '${hp?[k] ?? ''}'.trim();
      return v.isNotEmpty ? v : fallback;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Eyebrow
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(
                color: ShamiitPalette.cyan,
                shape: BoxShape.circle,
                boxShadow: [BoxShadow(color: ShamiitPalette.cyan.withValues(alpha: 0.8), blurRadius: 10)],
              ),
            ),
            const SizedBox(width: 9),
            Flexible(
              child: Text(
                pStr('eyebrow', 'SOFTWARE  •  AI  •  DIGITAL INNOVATION'),
                style: ShamiitPalette.sans(
                  fontSize: isCompact ? 10.5 : 11.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 2.0,
                  color: Colors.white.withValues(alpha: 0.88),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),
        Semantics(
          header: true,
          label: '${pStr('hero_title', 'We engineer')} ${pStr('hero_highlight', 'what’s next.')}',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                pStr('hero_title', 'We engineer'),
                style: ShamiitPalette.serif(
                  fontSize: isWide ? 62 : (isCompact ? 38 : 48),
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                  height: 1.03,
                  letterSpacing: -1.4,
                ),
              ),
              GradientText(
                pStr('hero_highlight', 'what’s next.'),
                gradient: ShamiitPalette.textLightGradient,
                style: ShamiitPalette.serif(
                  fontSize: isWide ? 64 : (isCompact ? 39 : 49),
                  fontWeight: FontWeight.w600,
                  fontStyle: FontStyle.italic,
                  color: Colors.white,
                  height: 1.08,
                  letterSpacing: -1.2,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Text(
            pStr(
              'hero_subtitle',
              'We build intelligent software, AI-powered workflows and digital products that solve real problems, create impact and drive long-term growth.',
            ),
            style: ShamiitPalette.sans(
              fontSize: isWide ? 16 : 14.5,
              color: const Color(0xFFD6DEEC),
              height: 1.62,
            ),
          ),
        ),
        const SizedBox(height: 26),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            ShamiitGradientButton(
              label: pStr('primary_cta_label', 'Discuss your project'),
              route: pStr('primary_cta_href', '/start-a-project'),
              gradient: const LinearGradient(
                colors: [Color(0xFF7C3AED), Color(0xFF853BFF)],
              ),
              onPressed: widget.onDiscussProject,
            ),
            ShamiitRouteLink(
              route: pStr('secondary_cta_href', '/products'),
              onTapOverride: widget.onExploreProducts,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.05),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                      color: Colors.white.withValues(alpha: 0.32)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.play_arrow_rounded,
                        size: 18, color: Colors.white),
                    const SizedBox(width: 8),
                    Text(
                      pStr('secondary_cta_label', 'Explore our products'),
                      style: ShamiitPalette.sans(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: Colors.white),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 22),
        Wrap(
          spacing: 14,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            _TrustChip(Icons.account_balance_outlined, 'MCA Registered LLP'),
            _TrustChip(Icons.location_on_outlined, 'Greater Noida, India'),
            _TrustChip(Icons.verified_outlined, 'LLPIN: ABZ-3395'),
          ],
        ),
      ],
    );
  }

  Widget _build3DStage(bool disableMotion) {
    final partners = widget.stats['partners'] ?? 3;
    final institutes = widget.stats['institutes'] ?? 35;

    final matrix = Matrix4.identity()
      ..setEntry(3, 2, 0.0011)
      ..rotateY(_tilt.dx * 0.14)
      ..rotateX(-_tilt.dy * 0.10);

    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      transformAlignment: Alignment.center,
      transform: matrix,
      child: AspectRatio(
        aspectRatio: 16 / 9.2,
        child: Stack(
          alignment: Alignment.center,
          children: [
            // Soft outer neon aura
            Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(28),
                boxShadow: [
                  BoxShadow(
                    color: ShamiitPalette.violet.withValues(alpha: 0.28),
                    blurRadius: 68,
                    spreadRadius: 4,
                  ),
                ],
              ),
            ),
            // Animated orbital shimmer behind image
            if (!disableMotion)
              Positioned.fill(
                child: AnimatedBuilder(
                  animation: _orbitCtrl,
                  builder: (_, __) => CustomPaint(
                    painter: _OrbitalGlowPainter(_orbitCtrl.value),
                  ),
                ),
              ),
            // Seamless feathered 3D ecosystem cube visual
            Positioned.fill(
              child: Semantics(
                image: true,
                label: 'SHAMIIT 3D Technology Ecosystem Cube and Digital Architecture',
                child: ShaderMask(
                  shaderCallback: (rect) => const RadialGradient(
                    center: Alignment.center,
                    radius: 0.72,
                    colors: [Colors.white, Colors.white, Colors.transparent],
                    stops: [0.0, 0.68, 1.0],
                  ).createShader(rect),
                  blendMode: BlendMode.dstIn,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(22),
                    child: Image.asset(
                      'assets/images/hero_ecosystem_3d.jpg',
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => Container(
                        color: ShamiitPalette.navyCard,
                        alignment: Alignment.center,
                        child: const Icon(Icons.view_in_ar_rounded, size: 72, color: ShamiitPalette.cyan),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            // Floating glass live telemetry pills at bottom corners
            Positioned(
              left: 12,
              bottom: 10,
              child: _FloatingStatGlass(
                value: '$partners+',
                label: 'Active Partners',
                accent: ShamiitPalette.cyan,
              ),
            ),
            Positioned(
              right: 12,
              bottom: 10,
              child: _FloatingStatGlass(
                value: '$institutes+',
                label: 'Institutes',
                accent: ShamiitPalette.purple,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCapabilityStrip(bool isWide) {
    final caps = const [
      (Icons.code_rounded, 'Software Engineering', 'Build robust, scalable solutions'),
      (Icons.memory_rounded, 'AI & Automation', 'Turn ideas into intelligent workflows'),
      (Icons.layers_rounded, 'Enterprise Platforms', 'Digitize, integrate and scale operations'),
      (Icons.view_in_ar_rounded, 'Digital Products', 'Our own products across education, fitness, agriculture & careers'),
    ];

    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            const Color(0xFF161E3E).withValues(alpha: 0.84),
            const Color(0xFF0C122A).withValues(alpha: 0.90),
          ],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.36),
            blurRadius: 36,
            offset: const Offset(0, 14),
          ),
        ],
      ),
      child: LayoutBuilder(
        builder: (context, c) {
          final cols = c.maxWidth >= 980 ? 4 : (c.maxWidth >= 560 ? 2 : 1);
          final cellW = c.maxWidth / cols;
          return Wrap(
            children: List.generate(caps.length, (i) {
              final item = caps[i];
              final showRightBorder = (i + 1) % cols != 0;
              final showBottomBorder = i < caps.length - cols;
              return Container(
                width: cellW,
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
                decoration: BoxDecoration(
                  border: Border(
                    right: showRightBorder
                        ? BorderSide(color: Colors.white.withValues(alpha: 0.08))
                        : BorderSide.none,
                    bottom: showBottomBorder
                        ? BorderSide(color: Colors.white.withValues(alpha: 0.08))
                        : BorderSide.none,
                  ),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: ShamiitPalette.violet.withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(11),
                        border: Border.all(color: ShamiitPalette.purple.withValues(alpha: 0.32)),
                      ),
                      child: Icon(item.$1, color: const Color(0xFFC4B5FD), size: 20),
                    ),
                    const SizedBox(width: 13),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.$2,
                            style: ShamiitPalette.sans(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                              height: 1.25,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            item.$3,
                            style: ShamiitPalette.sans(
                              fontSize: 11.8,
                              color: const Color(0xFFCBD5E1),
                              height: 1.4,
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
        },
      ),
    );
  }
}

class _TrustChip extends StatelessWidget {
  final IconData icon;
  final String text;
  const _TrustChip(this.icon, this.text);

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: const Color(0xFF94A3B8)),
        const SizedBox(width: 6),
        Text(
          text,
          style: ShamiitPalette.sans(fontSize: 12.2, color: const Color(0xFFCBD5E1), fontWeight: FontWeight.w500),
        ),
      ],
    );
  }
}

class _FloatingStatGlass extends StatelessWidget {
  final String value;
  final String label;
  final Color accent;
  const _FloatingStatGlass({required this.value, required this.label, required this.accent});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: ShamiitPalette.navy.withValues(alpha: 0.78),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: accent.withValues(alpha: 0.42)),
        boxShadow: [
          BoxShadow(color: accent.withValues(alpha: 0.2), blurRadius: 16),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(color: accent, shape: BoxShape.circle),
          ),
          const SizedBox(width: 7),
          Text(
            value,
            style: ShamiitPalette.sans(fontSize: 13, fontWeight: FontWeight.w800, color: Colors.white, height: 1),
          ),
          const SizedBox(width: 5),
          Text(
            label,
            style: ShamiitPalette.sans(fontSize: 11, color: const Color(0xFFCBD5E1), height: 1),
          ),
        ],
      ),
    );
  }
}

class _HeroGridPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = ShamiitPalette.violet.withValues(alpha: 0.065)
      ..strokeWidth = 1;
    const step = 62.0;
    for (double x = 0; x < size.width; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), p);
    }
    final p2 = Paint()
      ..color = ShamiitPalette.cyan.withValues(alpha: 0.05)
      ..strokeWidth = 1;
    for (double y = 0; y < size.height; y += step) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), p2);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _OrbitalGlowPainter extends CustomPainter {
  final double t;
  _OrbitalGlowPainter(this.t);

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final cy = size.height / 2;
    final rx = size.width * 0.44;
    final ry = size.height * 0.24;

    canvas.save();
    canvas.translate(cx, cy);
    canvas.rotate(-0.22);
    canvas.drawOval(
      Rect.fromCenter(center: Offset.zero, width: rx * 2, height: ry * 2),
      Paint()
        ..color = ShamiitPalette.cyan.withValues(alpha: 0.22)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.3,
    );
    final a = t * 2 * math.pi;
    final px = math.cos(a) * rx;
    final py = math.sin(a) * ry;
    canvas.drawCircle(
      Offset(px, py),
      4,
      Paint()..color = ShamiitPalette.cyan.withValues(alpha: 0.9),
    );
    canvas.drawCircle(
      Offset(px, py),
      11,
      Paint()..color = ShamiitPalette.cyan.withValues(alpha: 0.28),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _OrbitalGlowPainter oldDelegate) => oldDelegate.t != t;
}
