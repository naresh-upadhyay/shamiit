import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:shamiit_core/widgets/login_method_selector.dart' show BrandLogoBadge;

import '../../public/widgets/shamiit_design_tokens.dart';

enum ShamiitAuthVisualKind { loginLaptop, activationShield }

class ShamiitAuthPillar {
  final IconData icon;
  final String title;
  final String subtitle;

  const ShamiitAuthPillar({
    required this.icon,
    required this.title,
    required this.subtitle,
  });
}

/// Shared futuristic midnight-navy backdrop, wireframe hills, isometric 3D visual,
/// header bar, and glowing frosted glass card shell matching the SHAMIIT Company Login
/// and Partner Activation UI references.
class ShamiitAuthShell extends StatelessWidget {
  final String topActionLabel;
  final VoidCallback onTopAction;
  final String? badgeLabel;
  final IconData? badgeIcon;
  final String heroLine1;
  final String heroHighlight;
  final String heroSubtitle;
  final ShamiitAuthVisualKind visualKind;
  final List<ShamiitAuthPillar> pillars;
  final String cardSubtitle;
  final Widget cardChild;

  const ShamiitAuthShell({
    super.key,
    required this.topActionLabel,
    required this.onTopAction,
    this.badgeLabel,
    this.badgeIcon,
    required this.heroLine1,
    required this.heroHighlight,
    required this.heroSubtitle,
    required this.visualKind,
    required this.pillars,
    required this.cardSubtitle,
    required this.cardChild,
  });

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    final isWide = w >= 980;
    final isNarrow = w < 520;

    return Scaffold(
      backgroundColor: const Color(0xFF050816),
      body: SelectionArea(
        child: Stack(
          fit: StackFit.expand,
        children: [
          // Deep midnight gradient + radial violet/cyan glows
          Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color(0xFF050716),
                  Color(0xFF0A0E29),
                  Color(0xFF080D22),
                ],
              ),
            ),
          ),
          Positioned(
            left: -140,
            top: -80,
            child: _GlowBlob(
              size: 520,
              color: ShamiitPalette.violet.withValues(alpha: 0.28),
            ),
          ),
          Positioned(
            right: -110,
            top: 80,
            child: _GlowBlob(
              size: 460,
              color: const Color(0xFF4F46E5).withValues(alpha: 0.22),
            ),
          ),
          Positioned(
            right: 80,
            bottom: -140,
            child: _GlowBlob(
              size: 420,
              color: ShamiitPalette.cyan.withValues(alpha: 0.16),
            ),
          ),
          // Flowing wireframe contour hills
          Positioned.fill(
            child: IgnorePointer(
              child: CustomPaint(painter: _AuthWireframePainter()),
            ),
          ),

          // Main scrollable responsive layout
          SafeArea(
            child: Column(
              children: [
                // Top Brand + Back Button Bar
                Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: isWide ? 44 : 16,
                    vertical: isNarrow ? 10 : 12,
                  ),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 1320),
                      child: Row(
                        children: [
                          Expanded(
                            child: InkWell(
                              onTap: () => context.go('/'),
                              borderRadius: BorderRadius.circular(12),
                              child: Row(
                                children: [
                                  const ShamiitBrandMark(size: 36),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          'SHAMIIT®',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: ShamiitPalette.sans(
                                            fontSize: isNarrow ? 16 : 19,
                                            fontWeight: FontWeight.w800,
                                            color: Colors.white,
                                            height: 1.05,
                                          ),
                                        ),
                                        if (!isNarrow)
                                          Text(
                                            'Shami Innovation and Technologies LLP',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: ShamiitPalette.sans(
                                              fontSize: 10.2,
                                              color: Colors.white
                                                  .withValues(alpha: 0.68),
                                              height: 1.2,
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Flexible(
                            flex: 0,
                            child: OutlinedButton.icon(
                              onPressed: onTopAction,
                              style: OutlinedButton.styleFrom(
                                foregroundColor: Colors.white,
                                backgroundColor:
                                    Colors.white.withValues(alpha: 0.05),
                                side: BorderSide(
                                  color: Colors.white.withValues(alpha: 0.28),
                                ),
                                padding: EdgeInsets.symmetric(
                                  horizontal: isNarrow ? 10 : 18,
                                  vertical: 11,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                              icon: const Icon(Icons.arrow_back_rounded, size: 15),
                              label: Text(
                                topActionLabel,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: ShamiitPalette.sans(
                                  fontSize: isNarrow ? 11.8 : 12.8,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),

                // Two-column hero + glassmorphic card
                Expanded(
                  child: SingleChildScrollView(
                    padding: EdgeInsets.fromLTRB(
                      isWide ? 44 : 16,
                      isWide ? 4 : 4,
                      isWide ? 44 : 16,
                      14,
                    ),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 1260),
                        child: isWide
                            ? Row(
                                crossAxisAlignment: CrossAxisAlignment.center,
                                children: [
                                  Expanded(
                                    flex: 11,
                                    child: _buildHeroColumn(isWide, isNarrow),
                                  ),
                                  const SizedBox(width: 44),
                                  Expanded(
                                    flex: 10,
                                    child: _buildGlassCard(isNarrow),
                                  ),
                                ],
                              )
                            : Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  _buildCompactMobileHeader(isNarrow),
                                  const SizedBox(height: 18),
                                  _buildGlassCard(isNarrow),
                                  const SizedBox(height: 24),
                                  _buildPillarsGrid(isNarrow),
                                ],
                              ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
        ),
      ),
    );
  }

  Widget _buildHeroColumn(bool isWide, bool isNarrow) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (badgeLabel != null) ...[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.06),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: ShamiitPalette.purple.withValues(alpha: 0.45),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (badgeIcon != null) ...[
                  Icon(badgeIcon, size: 15, color: const Color(0xFFC4B5FD)),
                  const SizedBox(width: 8),
                ],
                Text(
                  badgeLabel!,
                  style: ShamiitPalette.sans(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: Colors.white.withValues(alpha: 0.92),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
        ],
        Text(
          heroLine1,
          style: ShamiitPalette.serif(
            fontSize: 40,
            color: Colors.white,
            height: 1.05,
            letterSpacing: -0.8,
          ),
        ),
        GradientText(
          heroHighlight,
          gradient: ShamiitPalette.textLightGradient,
          style: ShamiitPalette.serif(
            fontSize: 40,
            height: 1.08,
            letterSpacing: -0.8,
          ),
        ),
        const SizedBox(height: 10),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Text(
            heroSubtitle,
            style: ShamiitPalette.sans(
              fontSize: 14,
              color: const Color(0xFFD6DEEC),
              height: 1.5,
            ),
          ),
        ),
        const SizedBox(height: 14),
        _build3DArtwork(height: 200),
        const SizedBox(height: 14),
        _buildPillarsGrid(isNarrow),
      ],
    );
  }

  Widget _build3DArtwork({required double height}) {
    final assetPath = visualKind == ShamiitAuthVisualKind.loginLaptop
        ? 'assets/images/hero_login_3d.jpg'
        : 'assets/images/hero_activate_shield_3d.jpg';
    return SizedBox(
      height: height,
      width: double.infinity,
      child: ShaderMask(
        shaderCallback: (rect) => const RadialGradient(
          center: Alignment.center,
          radius: 0.72,
          colors: [Colors.white, Colors.white, Colors.transparent],
          stops: [0.0, 0.72, 1.0],
        ).createShader(rect),
        blendMode: BlendMode.dstIn,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(20),
          child: Image.asset(
            assetPath,
            fit: BoxFit.cover,
            errorBuilder: (_, __, ___) => CustomPaint(
              painter: _Auth3DVisualPainter(visualKind),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCompactMobileHeader(bool isNarrow) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (badgeLabel != null) ...[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.06),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: ShamiitPalette.purple.withValues(alpha: 0.45),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (badgeIcon != null) ...[
                  Icon(badgeIcon, size: 13, color: const Color(0xFFC4B5FD)),
                  const SizedBox(width: 6),
                ],
                Text(
                  badgeLabel!,
                  style: ShamiitPalette.sans(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: Colors.white,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
        ],
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              '$heroLine1 ',
              style: ShamiitPalette.serif(
                fontSize: isNarrow ? 28 : 36,
                color: Colors.white,
              ),
            ),
            GradientText(
              heroHighlight,
              gradient: ShamiitPalette.textLightGradient,
              style: ShamiitPalette.serif(
                fontSize: isNarrow ? 28 : 36,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          heroSubtitle,
          style: ShamiitPalette.sans(
            fontSize: 13.5,
            color: const Color(0xFFCBD5E1),
            height: 1.5,
          ),
        ),
      ],
    );
  }

  Widget _buildPillarsGrid(bool isNarrow) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final threeCols = constraints.maxWidth >= 460;
        if (!threeCols) {
          return Column(
            children: pillars
                .map((p) => Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Row(
                        children: [
                          Icon(p.icon, size: 18, color: const Color(0xFFC4B5FD)),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(p.title,
                                    style: ShamiitPalette.sans(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                        color: Colors.white)),
                                Text(p.subtitle,
                                    style: ShamiitPalette.sans(
                                        fontSize: 11.5,
                                        color: Colors.white60)),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ))
                .toList(),
          );
        }
        return IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: List.generate(pillars.length, (i) {
              final p = pillars[i];
              return Expanded(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    border: i < pillars.length - 1
                        ? Border(
                            right: BorderSide(
                              color: Colors.white.withValues(alpha: 0.14),
                            ),
                          )
                        : null,
                  ),
                  child: Column(
                    children: [
                      Icon(p.icon, size: 20, color: const Color(0xFFC4B5FD)),
                      const SizedBox(height: 6),
                      Text(
                        p.title,
                        textAlign: TextAlign.center,
                        style: ShamiitPalette.sans(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        p.subtitle,
                        textAlign: TextAlign.center,
                        style: ShamiitPalette.sans(
                          fontSize: 11,
                          color: Colors.white.withValues(alpha: 0.65),
                          height: 1.35,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }),
          ),
        );
      },
    );
  }

  Widget _buildGlassCard(bool isNarrow) {
    return Container(
      padding: EdgeInsets.all(isNarrow ? 18 : 22),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            const Color(0xFF1A1E46).withValues(alpha: 0.88),
            const Color(0xFF0E1330).withValues(alpha: 0.94),
          ],
        ),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: const Color(0xFF853BFF).withValues(alpha: 0.48),
          width: 1.3,
        ),
        boxShadow: [
          BoxShadow(
            color: ShamiitPalette.violet.withValues(alpha: 0.24),
            blurRadius: 48,
            spreadRadius: 2,
            offset: const Offset(0, 14),
          ),
          BoxShadow(
            color: ShamiitPalette.cyan.withValues(alpha: 0.08),
            blurRadius: 36,
            offset: const Offset(12, 16),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Top Glowing SHAMIIT Icon + Company Title Header
          Container(
            width: 44,
            height: 44,
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: const Color(0xFF11183A),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: ShamiitPalette.purple.withValues(alpha: 0.55),
              ),
              boxShadow: [
                BoxShadow(
                  color: ShamiitPalette.violet.withValues(alpha: 0.35),
                  blurRadius: 16,
                ),
              ],
            ),
            child: const Stack(
              alignment: Alignment.center,
              children: [
                Opacity(
                  opacity: 0.01,
                  child: BrandLogoBadge(
                    size: 36,
                    borderRadius: 10,
                    fallbackIcon: Icons.hub_rounded,
                  ),
                ),
                ShamiitBrandMark(size: 26),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'SHAMIIT®',
            style: ShamiitPalette.sans(
              fontSize: 19,
              fontWeight: FontWeight.w800,
              color: Colors.white,
              letterSpacing: 0.4,
            ),
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              Expanded(
                child: Container(
                  height: 1,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        Colors.transparent,
                        ShamiitPalette.violet.withValues(alpha: 0.6),
                      ],
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Text(
                  cardSubtitle,
                  style: ShamiitPalette.sans(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: Colors.white.withValues(alpha: 0.88),
                  ),
                ),
              ),
              Expanded(
                child: Container(
                  height: 1,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        ShamiitPalette.cyan.withValues(alpha: 0.6),
                        Colors.transparent,
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          cardChild,
        ],
      ),
    );
  }
}

/// Shared dark-glass input styling & field helper for auth screens.
InputDecoration shamiitAuthInputDecoration({
  required String hint,
  required IconData prefixIcon,
  Widget? suffixIcon,
}) {
  return InputDecoration(
    hintText: hint,
    hintStyle: ShamiitPalette.sans(
      fontSize: 13.5,
      color: Colors.white.withValues(alpha: 0.48),
    ),
    prefixIcon: Icon(prefixIcon, size: 19, color: const Color(0xFFB4A9E8)),
    suffixIcon: suffixIcon,
    filled: true,
    fillColor: const Color(0xFF0A0F29).withValues(alpha: 0.72),
    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(11),
      borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.16)),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(11),
      borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.18)),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(11),
      borderSide: const BorderSide(color: Color(0xFFA855F7), width: 1.5),
    ),
    errorBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(11),
      borderSide: const BorderSide(color: Color(0xFFEF4444)),
    ),
    focusedErrorBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(11),
      borderSide: const BorderSide(color: Color(0xFFEF4444), width: 1.5),
    ),
    errorStyle: ShamiitPalette.sans(
      fontSize: 11.5,
      color: const Color(0xFFFCA5A5),
    ),
  );
}

/// Full-width bright violet->cyan CTA button matching the login/activation screenshots.
class ShamiitAuthPrimaryButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool loading;
  final VoidCallback? onPressed;

  const ShamiitAuthPrimaryButton({
    super.key,
    required this.label,
    this.icon = Icons.arrow_forward_rounded,
    this.loading = false,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: onPressed != null
          ? SystemMouseCursors.click
          : SystemMouseCursors.basic,
      child: GestureDetector(
        onTap: loading ? null : onPressed,
        child: Container(
          width: double.infinity,
          height: 48,
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFF853BFF), Color(0xFF7B4DFF), Color(0xFF19D5F2)],
              begin: Alignment.centerLeft,
              end: Alignment.centerRight,
            ),
            borderRadius: BorderRadius.circular(12),
            boxShadow: [
              BoxShadow(
                color: ShamiitPalette.violet.withValues(alpha: 0.4),
                blurRadius: 22,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: loading
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.2,
                    color: Colors.white,
                  ),
                )
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: ShamiitPalette.sans(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Icon(icon, size: 17, color: Colors.white),
                  ],
                ),
        ),
      ),
    );
  }
}

/// Matching segmented toggle pill: "Password Login" | "Email OTP Login".
class ShamiitAuthModeToggle extends StatelessWidget {
  final int activeIndex;
  final ValueChanged<int> onChanged;

  const ShamiitAuthModeToggle({
    super.key,
    required this.activeIndex,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: const Color(0xFF0A0F28).withValues(alpha: 0.78),
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
      ),
      child: Row(
        children: [
          Expanded(
            child: _SegmentBtn(
              icon: Icons.lock_outline_rounded,
              label: 'Password Login',
              active: activeIndex == 0,
              onTap: () => onChanged(0),
            ),
          ),
          Expanded(
            child: _SegmentBtn(
              icon: Icons.mail_outline_rounded,
              label: 'Email OTP Login',
              active: activeIndex == 1,
              onTap: () => onChanged(1),
            ),
          ),
        ],
      ),
    );
  }
}

class _SegmentBtn extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback onTap;

  const _SegmentBtn({
    required this.icon,
    required this.label,
    required this.active,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 8),
        decoration: BoxDecoration(
          gradient: active
              ? const LinearGradient(
                  colors: [Color(0xFF853BFF), Color(0xFF6366F1)],
                )
              : null,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              icon,
              size: 15,
              color: active ? Colors.white : Colors.white70,
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: ShamiitPalette.sans(
                  fontSize: 12.5,
                  fontWeight: active ? FontWeight.w700 : FontWeight.w600,
                  color: active ? Colors.white : Colors.white70,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _GlowBlob extends StatelessWidget {
  final double size;
  final Color color;

  const _GlowBlob({required this.size, required this.color});

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(
            colors: [color, color.withValues(alpha: 0.0)],
          ),
        ),
      ),
    );
  }
}

class _AuthWireframePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final p1 = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0
      ..color = const Color(0x28853BFF);
    final p2 = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.8
      ..color = const Color(0x2419D5F2);

    for (var i = 0; i < 9; i++) {
      final dy = size.height * (0.68 + i * 0.032);
      final path = Path()..moveTo(0, dy);
      for (var x = 0.0; x <= size.width; x += size.width / 16) {
        final wave = math.sin(x / size.width * math.pi * 2 + i * 0.35) * 32;
        path.lineTo(x, dy + wave);
      }
      canvas.drawPath(path, i.isEven ? p1 : p2);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _Auth3DVisualPainter extends CustomPainter {
  final ShamiitAuthVisualKind kind;
  _Auth3DVisualPainter(this.kind);

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width * 0.48;
    final cy = size.height * 0.56;

    // Orbital ring glow
    canvas.drawOval(
      Rect.fromCenter(center: Offset(cx, cy + 28), width: 280, height: 84),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0
        ..shader = const LinearGradient(
          colors: [Color(0x00853BFF), Color(0xCC853BFF), Color(0xCC19D5F2), Color(0x0019D5F2)],
        ).createShader(Rect.fromLTWH(cx - 140, cy - 15, 280, 90)),
    );

    // Glowing isometric base pedestal
    final base = Path()
      ..moveTo(cx, cy + 10)
      ..lineTo(cx + 108, cy + 44)
      ..lineTo(cx, cy + 78)
      ..lineTo(cx - 108, cy + 44)
      ..close();
    canvas.drawPath(
      base,
      Paint()
        ..shader = const LinearGradient(
          colors: [Color(0xFF4F46E5), Color(0xFF853BFF), Color(0xFF19D5F2)],
        ).createShader(Rect.fromLTWH(cx - 110, cy + 10, 220, 70))
        ..style = PaintingStyle.fill,
    );
    canvas.drawPath(
      base,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..color = Colors.white.withValues(alpha: 0.45),
    );

    // Floating glass tile helper
    void drawGlassTile(Offset center, Size tSize, IconData icon) {
      final r = RRect.fromRectAndRadius(
        Rect.fromCenter(center: center, width: tSize.width, height: tSize.height),
        const Radius.circular(12),
      );
      canvas.drawRRect(
        r,
        Paint()..color = const Color(0xFF161D45).withValues(alpha: 0.85),
      );
      canvas.drawRRect(
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2
          ..color = const Color(0xFF19D5F2).withValues(alpha: 0.5),
      );
      final tp = TextPainter(
        text: TextSpan(
          text: String.fromCharCode(icon.codePoint),
          style: TextStyle(
            fontSize: 22,
            fontFamily: icon.fontFamily,
            package: icon.fontPackage,
            color: const Color(0xFFE0E7FF),
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, center - Offset(tp.width / 2, tp.height / 2));
    }

    if (kind == ShamiitAuthVisualKind.loginLaptop) {
      // Laptop screen tilted on pedestal
      final screen = RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(cx, cy - 26), width: 132, height: 92),
        const Radius.circular(12),
      );
      canvas.drawRRect(
        screen,
        Paint()
          ..shader = const LinearGradient(
            colors: [Color(0xFF1E1B4B), Color(0xFF4338CA), Color(0xFF0EA5E9)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ).createShader(screen.outerRect),
      );
      canvas.drawRRect(
        screen,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.8
          ..color = const Color(0xFF19D5F2).withValues(alpha: 0.7),
      );
      _drawCenterS(canvas, Offset(cx, cy - 26), 24);

      drawGlassTile(Offset(cx - 110, cy - 52), const Size(54, 44), Icons.groups_rounded);
      drawGlassTile(Offset(cx - 125, cy + 4), const Size(52, 42), Icons.layers_rounded);
      drawGlassTile(Offset(cx + 112, cy - 48), const Size(54, 44), Icons.bar_chart_rounded);
      drawGlassTile(Offset(cx + 118, cy + 8), const Size(52, 44), Icons.verified_user_outlined);
    } else {
      // Glowing Activation Security Shield
      final sh = Path()
        ..moveTo(cx, cy - 82)
        ..lineTo(cx + 58, cy - 58)
        ..cubicTo(cx + 58, cy - 8, cx + 38, cy + 28, cx, cy + 46)
        ..cubicTo(cx - 38, cy + 28, cx - 58, cy - 8, cx - 58, cy - 58)
        ..close();
      canvas.drawPath(
        sh,
        Paint()
          ..shader = const LinearGradient(
            colors: [Color(0xFF6366F1), Color(0xFF853BFF), Color(0xFF19D5F2)],
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
          ).createShader(Rect.fromLTWH(cx - 60, cy - 84, 120, 134)),
      );
      canvas.drawPath(
        sh,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0
          ..color = Colors.white.withValues(alpha: 0.65),
      );
      _drawCenterS(canvas, Offset(cx, cy - 22), 22);

      // Floating cyan checkmark badge
      canvas.drawCircle(
        Offset(cx + 42, cy + 16),
        18,
        Paint()..color = const Color(0xFF0EA5E9),
      );
      canvas.drawCircle(
        Offset(cx + 42, cy + 16),
        18,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = Colors.white,
      );
      final chk = Path()
        ..moveTo(cx + 34, cy + 16)
        ..lineTo(cx + 40, cy + 22)
        ..lineTo(cx + 51, cy + 10);
      canvas.drawPath(
        chk,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.8
          ..strokeCap = StrokeCap.round
          ..color = Colors.white,
      );

      drawGlassTile(Offset(cx - 114, cy - 42), const Size(54, 44), Icons.mail_outline_rounded);
      drawGlassTile(Offset(cx - 118, cy + 16), const Size(54, 44), Icons.vpn_key_outlined);
      drawGlassTile(Offset(cx + 114, cy - 34), const Size(54, 44), Icons.groups_outlined);
    }
  }

  void _drawCenterS(Canvas canvas, Offset center, double r) {
    final p = Path()
      ..moveTo(center.dx + r * 0.55, center.dy - r * 0.55)
      ..lineTo(center.dx - r * 0.25, center.dy - r * 0.55)
      ..cubicTo(center.dx - r * 0.7, center.dy - r * 0.55, center.dx - r * 0.7,
          center.dy - r * 0.05, center.dx - r * 0.1, center.dy)
      ..lineTo(center.dx + r * 0.25, center.dy + r * 0.06)
      ..cubicTo(center.dx + r * 0.7, center.dy + r * 0.14, center.dx + r * 0.65,
          center.dy + r * 0.62, center.dx - r * 0.55, center.dy + r * 0.62);
    canvas.drawPath(
      p,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 6.5
        ..strokeCap = StrokeCap.round
        ..color = Colors.white.withValues(alpha: 0.92),
    );
  }

  @override
  bool shouldRepaint(covariant _Auth3DVisualPainter oldDelegate) =>
      oldDelegate.kind != kind;
}
