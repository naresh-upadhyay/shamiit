import 'package:flutter/foundation.dart' show kIsWeb, visibleForTesting;
import 'package:flutter/gestures.dart' show kMiddleMouseButton, kPrimaryMouseButton;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HardwareKeyboard;
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:url_launcher/link.dart';
import 'package:url_launcher/url_launcher.dart';

import 'shamiit_web_link_helper.dart';

void _ensureWebTracker() {
  if (!kIsWeb) return;
  initShamiitWebLinkTracker(
    wasNewTabJustTriggered: () => shamiitWasNewTabJustTriggered(windowMs: 450),
    markNewTabTriggered: shamiitMarkNewTabTriggered,
    openNewTabUrl: shamiitOpenInNewTab,
  );
}

/// Returns true if Ctrl, Cmd (Meta), or Shift is currently held down for new-tab click.
bool shamiitIsNewTabModifierPressed() {
  final kb = HardwareKeyboard.instance;
  return kb.isControlPressed ||
      kb.isMetaPressed ||
      kb.isShiftPressed ||
      shamiitWebHasRecentNewTabModifier();
}

DateTime? _shamiitLastNewTabAt;

/// Records that a new-tab open was just triggered so delayed gesture callbacks
/// (e.g. inside SelectionArea or nested InkWell) do not navigate the current tab.
void shamiitMarkNewTabTriggered() {
  _shamiitLastNewTabAt = DateTime.now();
}

@visibleForTesting
void shamiitResetNewTabState() {
  _shamiitLastNewTabAt = null;
}

/// Returns true if a new-tab action was triggered within the last [windowMs] ms.
bool shamiitWasNewTabJustTriggered({int windowMs = 350}) {
  final ts = _shamiitLastNewTabAt;
  if (ts == null) return false;
  return DateTime.now().difference(ts).inMilliseconds <= windowMs;
}

/// Returns false when Ctrl/Cmd/Shift is pressed or a new-tab click just occurred.
bool shamiitShouldHandleNormalTap() {
  if (shamiitIsNewTabModifierPressed() || shamiitWasNewTabJustTriggered()) {
    return false;
  }
  return true;
}

/// Opens an internal app route or external URL in a fresh browser tab/window.
Future<void> shamiitOpenInNewTab(String route) async {
  final r = route.trim();
  if (r.isEmpty) return;
  final isExt = r.startsWith('http://') ||
      r.startsWith('https://') ||
      r.startsWith('mailto:') ||
      r.startsWith('tel:');
  final parsed = Uri.tryParse(isExt ? r : (r.startsWith('/') ? r : '/$r')) ??
      Uri(path: '/');
  final target = isExt
      ? parsed
      : (kIsWeb ? Uri.base.resolveUri(parsed) : parsed);
  await launchUrl(
    target,
    mode: LaunchMode.platformDefault,
    webOnlyWindowName: '_blank',
  );
}

/// Navigates via [context.go] on normal clicks, or opens a new tab on Ctrl/Cmd/Shift+Click.
void shamiitSmartNavigate(BuildContext context, String route) {
  if (shamiitWasNewTabJustTriggered()) return;
  final r = route.trim();
  if (r.isEmpty) return;
  final isExt = r.startsWith('http://') ||
      r.startsWith('https://') ||
      r.startsWith('mailto:') ||
      r.startsWith('tel:');
  if (shamiitIsNewTabModifierPressed()) {
    shamiitMarkNewTabTriggered();
    shamiitOpenInNewTab(r);
    return;
  }
  if (isExt) {
    shamiitOpenInNewTab(r);
  } else {
    context.go(r);
  }
}

/// Unified SHAMIIT futuristic design tokens matching the brand reference.
class ShamiitPalette {
  static const Color navy = Color(0xFF080D22);
  static const Color navyDeep = Color(0xFF060918);
  static const Color navyCard = Color(0xFF101735);
  static const Color violet = Color(0xFF853BFF);
  static const Color purple = Color(0xFFA855F7);
  static const Color cyan = Color(0xFF19D5F2);
  static const Color softBg = Color(0xFFF7F8FC);
  static const Color ink = Color(0xFF10172A);
  static const Color inkMuted = Color(0xFF5B667D);
  static const Color borderLight = Color(0x1610172A);
  static const Color borderDark = Color(0x20FFFFFF);

  static const LinearGradient brandGradient = LinearGradient(
    colors: [Color(0xFF853BFF), Color(0xFFA855F7), Color(0xFF19D5F2)],
    begin: Alignment.centerLeft,
    end: Alignment.centerRight,
  );

  static const LinearGradient ctaGradient = LinearGradient(
    colors: [Color(0xFF853BFF), Color(0xFF6D5CFF), Color(0xFF19D5F2)],
    begin: Alignment.centerLeft,
    end: Alignment.centerRight,
  );

  static const LinearGradient textLightGradient = LinearGradient(
    colors: [Color(0xFF9F67FF), Color(0xFFC084FC), Color(0xFF19D5F2)],
    begin: Alignment.centerLeft,
    end: Alignment.centerRight,
  );

  static const LinearGradient textDarkGradient = LinearGradient(
    colors: [Color(0xFF7C3AED), Color(0xFF9333EA), Color(0xFF0EA5E9)],
    begin: Alignment.centerLeft,
    end: Alignment.centerRight,
  );

  static TextStyle serif({
    required double fontSize,
    FontWeight fontWeight = FontWeight.w700,
    FontStyle fontStyle = FontStyle.normal,
    Color color = Colors.white,
    double height = 1.1,
    double letterSpacing = -0.5,
  }) {
    return GoogleFonts.fraunces(
      fontSize: fontSize,
      fontWeight: fontWeight,
      fontStyle: fontStyle,
      color: color,
      height: height,
      letterSpacing: letterSpacing,
    );
  }

  static TextStyle sans({
    required double fontSize,
    FontWeight fontWeight = FontWeight.w500,
    Color color = ink,
    double height = 1.5,
    double letterSpacing = 0,
    TextDecoration? decoration,
  }) {
    return GoogleFonts.plusJakartaSans(
      fontSize: fontSize,
      fontWeight: fontWeight,
      color: color,
      height: height,
      letterSpacing: letterSpacing,
      decoration: decoration,
    );
  }
}

/// Renders the real embossed metallic SHAMIIT 'S' brand mark image.
class ShamiitBrandMark extends StatelessWidget {
  final double size;
  const ShamiitBrandMark({super.key, this.size = 36});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: Image.asset(
        'assets/images/shamiit_logo_clean.png',
        width: size,
        height: size,
        fit: BoxFit.contain,
        filterQuality: FilterQuality.high,
        errorBuilder: (_, __, ___) => CustomPaint(painter: _ShamiitSPainter()),
      ),
    );
  }
}

class _ShamiitSPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 48.0;
    final rect = Offset.zero & size;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 7.4 * s
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..shader = const LinearGradient(
        colors: [Color(0xFF853BFF), Color(0xFF60A5FA), Color(0xFF19D5F2)],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ).createShader(rect);

    final path = Path()
      ..moveTo(35.5 * s, 11.5 * s)
      ..lineTo(18.5 * s, 11.5 * s)
      ..cubicTo(13.8 * s, 11.5 * s, 10 * s, 15.3 * s, 10 * s, 20 * s)
      ..cubicTo(10 * s, 24.1 * s, 13 * s, 27.6 * s, 17 * s, 28.3 * s)
      ..lineTo(29.5 * s, 30.4 * s)
      ..cubicTo(31.5 * s, 30.7 * s, 33 * s, 32.5 * s, 33 * s, 34.5 * s)
      ..cubicTo(33 * s, 36.7 * s, 31.2 * s, 38.5 * s, 29 * s, 38.5 * s)
      ..lineTo(11.5 * s, 38.5 * s);

    canvas.drawPath(path, paint);

    final sheen = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.4 * s
      ..strokeCap = StrokeCap.round
      ..color = const Color(0xB319D5F2);
    final top = Path()
      ..moveTo(35.5 * s, 11.5 * s)
      ..lineTo(18.5 * s, 11.5 * s)
      ..cubicTo(15.5 * s, 11.5 * s, 13.5 * s, 13.6 * s, 13.5 * s, 16.2 * s);
    canvas.drawPath(top, sheen);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Applies a gradient shader cleanly over display text.
class GradientText extends StatelessWidget {
  final String text;
  final TextStyle style;
  final Gradient gradient;
  final TextAlign? textAlign;

  const GradientText(
    this.text, {
    super.key,
    required this.style,
    this.gradient = ShamiitPalette.textLightGradient,
    this.textAlign,
  });

  @override
  Widget build(BuildContext context) {
    return ShaderMask(
      blendMode: BlendMode.srcIn,
      shaderCallback: (bounds) =>
          gradient.createShader(Rect.fromLTWH(0, 0, bounds.width, bounds.height)),
      child: Text(text, style: style, textAlign: textAlign),
    );
  }
}

/// Glowing violet→cyan gradient CTA button with hover lift.
class ShamiitGradientButton extends StatefulWidget {
  final String label;
  final IconData? icon;
  final VoidCallback onPressed;
  final String? route;
  final EdgeInsetsGeometry padding;
  final Gradient gradient;
  final double borderRadius;
  final double fontSize;

  const ShamiitGradientButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.route,
    this.icon = Icons.arrow_forward_rounded,
    this.padding = const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
    this.gradient = ShamiitPalette.ctaGradient,
    this.borderRadius = 12,
    this.fontSize = 14,
  });

  @override
  State<ShamiitGradientButton> createState() => _ShamiitGradientButtonState();
}

class _ShamiitGradientButtonState extends State<ShamiitGradientButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final pill = MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        transform: Matrix4.translationValues(0, _hovered ? -2 : 0, 0),
        padding: widget.padding,
        decoration: BoxDecoration(
          gradient: widget.gradient,
          borderRadius: BorderRadius.circular(widget.borderRadius),
          boxShadow: [
            BoxShadow(
              color: ShamiitPalette.violet.withValues(alpha: _hovered ? 0.5 : 0.34),
              blurRadius: _hovered ? 28 : 20,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              widget.label,
              style: ShamiitPalette.sans(
                fontSize: widget.fontSize,
                fontWeight: FontWeight.w700,
                color: Colors.white,
                height: 1.1,
              ),
            ),
            if (widget.icon != null) ...[
              const SizedBox(width: 8),
              Icon(widget.icon, size: widget.fontSize + 2, color: Colors.white),
            ],
          ],
        ),
      ),
    );
    if (widget.route != null && widget.route!.isNotEmpty) {
      return ShamiitRouteLink(
        route: widget.route!,
        onTapOverride: widget.onPressed,
        child: pill,
      );
    }
    return GestureDetector(
      onTap: () {
        if (!shamiitShouldHandleNormalTap()) return;
        widget.onPressed();
      },
      child: pill,
    );
  }
}

/// Semantic anchor link wrapper enabling Ctrl+click, Cmd+click, middle-click,
/// Shift+click, hover URL preview, and "Open link in new tab" across Flutter Web
/// (even inside SelectionArea or PopupMenus) while routing normal taps in-app.
class ShamiitRouteLink extends StatefulWidget {
  final String route;
  final Widget child;
  final VoidCallback? onTapOverride;

  const ShamiitRouteLink({
    super.key,
    required this.route,
    required this.child,
    this.onTapOverride,
  });

  @override
  State<ShamiitRouteLink> createState() => _ShamiitRouteLinkState();
}

class _ShamiitRouteLinkState extends State<ShamiitRouteLink> {
  Offset? _downPos;
  int _downButtons = 0;
  int? _activePointer;
  DateTime? _suppressTapUntil;

  bool get _isExternal {
    final r = widget.route.trim();
    return r.startsWith('http://') ||
        r.startsWith('https://') ||
        r.startsWith('mailto:') ||
        r.startsWith('tel:');
  }

  Uri get _resolvedUri {
    final r = widget.route.trim();
    if (r.isEmpty) return Uri(path: '/');
    if (_isExternal) return Uri.tryParse(r) ?? Uri(path: '/');
    final normalized = r.startsWith('/') ? r : '/$r';
    return Uri.tryParse(normalized) ?? Uri(path: '/');
  }

  bool _isSuppressed() {
    final until = _suppressTapUntil;
    if (until != null && DateTime.now().isBefore(until)) {
      return true;
    }
    return !shamiitShouldHandleNormalTap();
  }

  void _resetPointer() {
    _activePointer = null;
    _downPos = null;
    _downButtons = 0;
  }

  @override
  void initState() {
    super.initState();
    _ensureWebTracker();
  }

  @override
  Widget build(BuildContext context) {
    _ensureWebTracker();
    final uri = _resolvedUri;
    return Link(
      uri: uri,
      target: _isExternal ? LinkTarget.blank : LinkTarget.self,
      builder: (context, followLink) {
        return Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: (event) {
            _activePointer = event.pointer;
            _downPos = event.position;
            _downButtons = event.buttons;
          },
          onPointerCancel: (_) => _resetPointer(),
          onPointerUp: (event) {
            final samePointer = _activePointer == event.pointer;
            final downPos = _downPos;
            final downButtons = _downButtons;
            _resetPointer();
            if (!samePointer || downPos == null) return;
            if ((event.position - downPos).distance > 14.0) return;

            final isMiddleClick = (downButtons & kMiddleMouseButton) != 0;
            final isPrimaryClick = (downButtons & kPrimaryMouseButton) != 0 ||
                downButtons == 0;
            final hasNewTabModifier = shamiitIsNewTabModifierPressed();

            if (isMiddleClick) {
              _suppressTapUntil =
                  DateTime.now().add(const Duration(milliseconds: 450));
              shamiitMarkNewTabTriggered();
              // On web, if middle-click hit a native <a> element, Chrome opens it via auxclick.
              if (!(kIsWeb && shamiitWebLastPointerTargetedAnchor())) {
                shamiitOpenInNewTab(widget.route);
              }
              return;
            }

            if (isPrimaryClick && hasNewTabModifier) {
              _suppressTapUntil =
                  DateTime.now().add(const Duration(milliseconds: 450));
              if (!shamiitWasNewTabJustTriggered()) {
                shamiitMarkNewTabTriggered();
                shamiitOpenInNewTab(widget.route);
              }
            }
          },
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                if (_isSuppressed()) {
                  if (shamiitIsNewTabModifierPressed() &&
                      !shamiitWasNewTabJustTriggered()) {
                    _suppressTapUntil =
                        DateTime.now().add(const Duration(milliseconds: 450));
                    shamiitMarkNewTabTriggered();
                    shamiitOpenInNewTab(widget.route);
                  }
                  return;
                }
                if (widget.onTapOverride != null) {
                  widget.onTapOverride!.call();
                } else if (_isExternal) {
                  followLink?.call();
                } else {
                  context.go(_resolvedUri.toString());
                }
              },
              child: widget.child,
            ),
          ),
        );
      },
    );
  }
}
