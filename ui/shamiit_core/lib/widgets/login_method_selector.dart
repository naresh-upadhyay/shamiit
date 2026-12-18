import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shamiit_core/config/app_config.dart';
import 'package:shamiit_core/providers/system_config_provider.dart';

/// Shared SHAMIIT brand logo square badge that renders the uploaded company
/// logo configured in Company Config (`systemConfigProvider.systemLogo`),
/// falling back cleanly to the bundled brand asset and finally an icon badge.
class BrandLogoBadge extends ConsumerWidget {
  final double size;
  final double borderRadius;
  final IconData fallbackIcon;
  final Color? fallbackGradientEnd;
  final String? logoUrl;

  const BrandLogoBadge({
    super.key,
    this.size = 42,
    this.borderRadius = 12,
    this.fallbackIcon = Icons.hub_rounded,
    this.fallbackGradientEnd,
    this.logoUrl,
  });

  Widget _iconFallback(Color primary, Color endColor) {
    return Container(
      alignment: Alignment.center,
      decoration: BoxDecoration(
        gradient: LinearGradient(colors: [primary, endColor]),
        borderRadius: BorderRadius.circular(borderRadius),
      ),
      child: Icon(
        fallbackIcon,
        color: Colors.white,
        size: size * 0.5,
      ),
    );
  }

  Widget _assetFallback(Color primary, Color endColor) {
    return Image.asset(
      'assets/images/shamiit_logo.png',
      fit: BoxFit.cover,
      errorBuilder: (_, __, ___) => _iconFallback(primary, endColor),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final primary = Theme.of(context).colorScheme.primary;
    final endColor =
        fallbackGradientEnd ?? Color.lerp(primary, const Color(0xFF06B6D4), 0.35) ?? primary;
    final rawLogo = (logoUrl ?? ref.watch(systemConfigProvider)?.systemLogo ?? '').trim();

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(borderRadius),
      ),
      clipBehavior: Clip.antiAlias,
      child: rawLogo.isNotEmpty
          ? Image.network(
              AppConfig.resolveUrl(rawLogo),
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => _assetFallback(primary, endColor),
            )
          : _assetFallback(primary, endColor),
    );
  }
}

/// Password vs Email OTP segmented switcher matching the School/Institute Admin portal.
class LoginMethodSelector extends StatelessWidget {
  final int activeTab;
  final ValueChanged<int> onChanged;

  const LoginMethodSelector({
    super.key,
    required this.activeTab,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    Widget buildTab({
      required int index,
      required IconData icon,
      required String label,
    }) {
      final selected = activeTab == index;
      return Expanded(
        child: InkWell(
          onTap: () => onChanged(index),
          borderRadius: BorderRadius.circular(12),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            height: 44,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              color: selected
                  ? primary.withValues(alpha: isDark ? 0.2 : 0.1)
                  : (isDark ? const Color(0xFF1E293B) : const Color(0xFFF8FAFC)),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: selected
                    ? primary
                    : (isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
                width: selected ? 1.5 : 1,
              ),
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    icon,
                    size: 16,
                    color: selected
                        ? primary
                        : (isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B)),
                  ),
                  const SizedBox(width: 7),
                  Text(
                    label,
                    style: GoogleFonts.dmSans(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: selected
                          ? primary
                          : (isDark ? const Color(0xFFCBD5E1) : const Color(0xFF475569)),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Row(
      children: [
        buildTab(
          index: 0,
          icon: Icons.lock_outline_rounded,
          label: 'Password Login',
        ),
        const SizedBox(width: 12),
        buildTab(
          index: 1,
          icon: Icons.mark_email_read_outlined,
          label: 'Email OTP Login',
        ),
      ],
    );
  }
}
