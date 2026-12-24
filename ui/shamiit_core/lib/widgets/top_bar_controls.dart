import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';

import '../providers/user_appearance_provider.dart';

typedef SaveDisplayPreferencesCallback = Future<void> Function({
  String? themeMode,
  double? zoomScale,
  bool? hideHorizontalScrollbar,
});

/// Top bar quick Display Controls pill button (`Zoom %`, Theme, and
/// Global Hide Horizontal Scrollbar toggle) with instant DB sync.
class TopBarDisplayMenuButton extends ConsumerWidget {
  final SaveDisplayPreferencesCallback onSavePreferences;
  final VoidCallback? onOpenProfilePreferences;
  final bool compact;

  const TopBarDisplayMenuButton({
    super.key,
    required this.onSavePreferences,
    this.onOpenProfilePreferences,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appearance = ref.watch(userAppearanceProvider);
    final zoomPct = (normalizeZoomScale(appearance.desktopZoomScale) * 100).round();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primary = Theme.of(context).colorScheme.primary;

    return Tooltip(
      message: 'Display & Zoom Preferences ($zoomPct%)',
      child: InkWell(
        onTap: () => _showDisplayPopover(context),
        borderRadius: BorderRadius.circular(10),
        child: Container(
          height: 34,
          padding: EdgeInsets.symmetric(horizontal: compact ? 8 : 10),
          decoration: BoxDecoration(
            color: zoomPct != 100 || appearance.hideHorizontalScrollbar
                ? primary.withValues(alpha: isDark ? 0.22 : 0.11)
                : (isDark
                    ? Colors.white.withValues(alpha: 0.05)
                    : const Color(0xFFF1F5F9)),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: zoomPct != 100 || appearance.hideHorizontalScrollbar
                  ? primary.withValues(alpha: 0.45)
                  : (isDark
                      ? const Color(0xFF334155)
                      : const Color(0xFFE2E8F0)),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.tune_rounded, size: 15, color: primary),
              if (!compact) ...[
                const SizedBox(width: 5),
                Text(
                  '$zoomPct%',
                  style: GoogleFonts.dmSans(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: isDark ? Colors.white : const Color(0xFF0F172A),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  void _showDisplayPopover(BuildContext context) {
    showDialog(
      context: context,
      barrierColor: Colors.black26,
      builder: (ctx) => _DisplayPopoverDialog(
        onSavePreferences: onSavePreferences,
        onOpenProfilePreferences: onOpenProfilePreferences,
      ),
    );
  }
}

class _DisplayPopoverDialog extends ConsumerWidget {
  final SaveDisplayPreferencesCallback onSavePreferences;
  final VoidCallback? onOpenProfilePreferences;

  const _DisplayPopoverDialog({
    required this.onSavePreferences,
    this.onOpenProfilePreferences,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appearance = ref.watch(userAppearanceProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primary = Theme.of(context).colorScheme.primary;
    final activeZoom = normalizeZoomScale(appearance.desktopZoomScale);
    final zoomPct = (activeZoom * 100).round();
    final activeTheme = normalizeVisualMode(appearance.themeMode);
    final presets = <double>[0.75, 0.85, 0.90, 1.00, 1.10, 1.25];

    return Align(
      alignment: Alignment.topRight,
      child: Padding(
        padding: const EdgeInsets.only(top: 66, right: 20, left: 16),
        child: Material(
          color: Colors.transparent,
          child: Container(
            width: 360,
            constraints: const BoxConstraints(maxHeight: 540),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF0F172A) : Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: isDark
                    ? const Color(0xFF1E293B)
                    : const Color(0xFFE2E8F0),
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: isDark ? 0.5 : 0.14),
                  blurRadius: 28,
                  offset: const Offset(0, 10),
                ),
              ],
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.display_settings_rounded,
                          size: 18, color: primary),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Display & Density Controls',
                          style: GoogleFonts.outfit(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w700,
                            color:
                                isDark ? Colors.white : const Color(0xFF0F172A),
                          ),
                        ),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.close_rounded, size: 17),
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Theme Mode',
                    style: GoogleFonts.dmSans(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: isDark
                          ? const Color(0xFF94A3B8)
                          : const Color(0xFF64748B),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: ['Light', 'Dark', 'System Mode'].map((mode) {
                      final sel = activeTheme == mode;
                      return Expanded(
                        child: Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: InkWell(
                            onTap: () {
                              ref
                                  .read(userAppearanceProvider.notifier)
                                  .setThemeMode(mode);
                              onSavePreferences(themeMode: mode);
                            },
                            borderRadius: BorderRadius.circular(8),
                            child: Container(
                              padding: const EdgeInsets.symmetric(vertical: 7),
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: sel
                                    ? primary
                                    : (isDark
                                        ? const Color(0xFF1E293B)
                                        : const Color(0xFFF1F5F9)),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                mode == 'System Mode' ? 'System' : mode,
                                style: GoogleFonts.dmSans(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: sel
                                      ? Colors.white
                                      : (isDark
                                          ? const Color(0xFFCBD5E1)
                                          : const Color(0xFF334155)),
                                ),
                              ),
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Desktop Viewport Zoom',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.dmSans(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: isDark
                                ? const Color(0xFF94A3B8)
                                : const Color(0xFF64748B),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                          color: primary.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          '$zoomPct%',
                          style: GoogleFonts.dmSans(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: primary,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: presets.map((preset) {
                      final pct = (preset * 100).round();
                      final sel = (activeZoom - preset).abs() < 0.015;
                      return InkWell(
                        onTap: () {
                          ref
                              .read(userAppearanceProvider.notifier)
                              .setDesktopZoomScale(preset);
                          onSavePreferences(zoomScale: preset);
                        },
                        borderRadius: BorderRadius.circular(8),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 5),
                          decoration: BoxDecoration(
                            color: sel
                                ? primary
                                : (isDark
                                    ? const Color(0xFF1E293B)
                                    : const Color(0xFFF8FAFC)),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: sel
                                  ? primary
                                  : (isDark
                                      ? const Color(0xFF334155)
                                      : const Color(0xFFE2E8F0)),
                            ),
                          ),
                          child: Text(
                            '$pct%',
                            style: GoogleFonts.dmSans(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: sel
                                  ? Colors.white
                                  : (isDark
                                      ? const Color(0xFFCBD5E1)
                                      : const Color(0xFF334155)),
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      IconButton(
                        tooltip: 'Zoom out 5%',
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.remove_circle_outline_rounded,
                            size: 18),
                        onPressed: () {
                          final next = normalizeZoomScale(activeZoom - 0.05);
                          ref
                              .read(userAppearanceProvider.notifier)
                              .setDesktopZoomScale(next);
                          onSavePreferences(zoomScale: next);
                        },
                      ),
                      Expanded(
                        child: Slider(
                          value: activeZoom.clamp(0.50, 1.50).toDouble(),
                          min: 0.50,
                          max: 1.50,
                          divisions: 20,
                          label: '$zoomPct%',
                          activeColor: primary,
                          onChanged: (v) {
                            ref
                                .read(userAppearanceProvider.notifier)
                                .setDesktopZoomScale(normalizeZoomScale(v));
                          },
                          onChangeEnd: (v) {
                            onSavePreferences(zoomScale: normalizeZoomScale(v));
                          },
                        ),
                      ),
                      IconButton(
                        tooltip: 'Zoom in 5%',
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.add_circle_outline_rounded,
                            size: 18),
                        onPressed: () {
                          final next = normalizeZoomScale(activeZoom + 0.05);
                          ref
                              .read(userAppearanceProvider.notifier)
                              .setDesktopZoomScale(next);
                          onSavePreferences(zoomScale: next);
                        },
                      ),
                    ],
                  ),
                  const Divider(height: 18),
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Hide Horizontal Scrollbars',
                              style: GoogleFonts.dmSans(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: isDark
                                    ? Colors.white
                                    : const Color(0xFF0F172A),
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Keeps mouse drag & Shift+Wheel scrolling active.',
                              style: GoogleFonts.dmSans(
                                fontSize: 11,
                                color: isDark
                                    ? const Color(0xFF94A3B8)
                                    : const Color(0xFF64748B),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Switch.adaptive(
                        value: appearance.hideHorizontalScrollbar,
                        activeThumbColor: Colors.white,
                        activeTrackColor: primary,
                        inactiveThumbColor: isDark
                            ? const Color(0xFFF8FAFC)
                            : Colors.white,
                        inactiveTrackColor: isDark
                            ? const Color(0xFF334155)
                            : const Color(0xFFCBD5E1),
                        trackOutlineColor:
                            WidgetStateProperty.resolveWith((states) {
                          if (states.contains(WidgetState.selected)) {
                            return primary.withValues(alpha: 0.25);
                          }
                          return isDark
                              ? const Color(0xFF475569)
                              : const Color(0xFF94A3B8);
                        }),
                        thumbIcon: WidgetStateProperty.resolveWith((states) {
                          if (states.contains(WidgetState.selected)) {
                            return Icon(Icons.check_rounded,
                                size: 14, color: primary);
                          }
                          return Icon(
                            Icons.close_rounded,
                            size: 11,
                            color: isDark
                                ? const Color(0xFF475569)
                                : const Color(0xFF94A3B8),
                          );
                        }),
                        onChanged: (val) {
                          ref
                              .read(userAppearanceProvider.notifier)
                              .setHideHorizontalScrollbar(val);
                          onSavePreferences(hideHorizontalScrollbar: val);
                        },
                      ),
                    ],
                  ),
                  if (onOpenProfilePreferences != null) ...[
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: () {
                          Navigator.of(context).pop();
                          onOpenProfilePreferences?.call();
                        },
                        icon: const Icon(Icons.palette_outlined, size: 15),
                        label: const Text('All Profile & Theme Settings'),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Modal dialog listing global portal keyboard shortcuts.
class TopBarShortcutsDialog extends StatelessWidget {
  const TopBarShortcutsDialog({super.key});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primary = Theme.of(context).colorScheme.primary;
    final rows = const <(String, String)>[
      ('Ctrl + K / ⌘K', 'Open Global Search & Command Palette'),
      ('Ctrl + B / ⌘B', 'Collapse or expand navigation sidebar'),
      ('Ctrl + + / - / 0', 'Adjust or reset desktop viewport zoom (100%)'),
      ('Ctrl + Click', 'Open any sidebar module or search result in a new tab'),
      ('Shift + / (?)', 'Show keyboard shortcuts reference'),
    ];
    return Dialog(
      backgroundColor: isDark ? const Color(0xFF0F172A) : Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.keyboard_rounded, color: primary, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Keyboard Shortcuts',
                      style: GoogleFonts.outfit(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.close_rounded, size: 18),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              for (final r in rows)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 7),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: primary.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                              color: primary.withValues(alpha: 0.35)),
                        ),
                        child: Text(
                          r.$1,
                          style: GoogleFonts.dmMono(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: primary,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          r.$2,
                          style: GoogleFonts.dmSans(fontSize: 13),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
