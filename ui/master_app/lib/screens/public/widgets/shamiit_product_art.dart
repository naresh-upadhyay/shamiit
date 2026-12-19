import 'dart:math' as math;
import 'package:flutter/material.dart';

/// Custom crisp vector artwork matching the pastel product cards
/// for EduSHAMIIT ERP, Kisan Mitra, and Offcampuscareer (zero network load).
class ProductIllustrationArt extends StatelessWidget {
  final String kind;
  const ProductIllustrationArt({super.key, required this.kind});

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: switch (kind) {
        'erp' => _ErpLaptopPainter(),
        'kisan' => _KisanFarmlandPainter(),
        _ => _JobsLaptopPainter(),
      },
      child: const SizedBox.expand(),
    );
  }
}

class _ErpLaptopPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    // Ground shadow
    canvas.drawOval(
      Rect.fromCenter(center: Offset(w * 0.52, h * 0.9), width: w * 0.78, height: h * 0.14),
      Paint()..color = const Color(0x88BAE6FD),
    );

    canvas.save();
    canvas.translate(w * 0.5, h * 0.52);
    canvas.rotate(-0.025);
    canvas.translate(-w * 0.5, -h * 0.52);

    // Lid
    final lid = RRect.fromRectAndRadius(
      Rect.fromLTWH(w * 0.14, h * 0.08, w * 0.72, h * 0.66),
      const Radius.circular(8),
    );
    canvas.drawRRect(
      lid,
      Paint()
        ..shader = const LinearGradient(
          colors: [Color(0xFF475569), Color(0xFF1E293B)],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ).createShader(lid.outerRect),
    );

    // Screen
    final scr = RRect.fromRectAndRadius(
      Rect.fromLTWH(w * 0.175, h * 0.125, w * 0.65, h * 0.57),
      const Radius.circular(4),
    );
    canvas.drawRRect(scr, Paint()..color = Colors.white);

    // Title bar
    canvas.drawRect(
      Rect.fromLTWH(w * 0.175, h * 0.125, w * 0.65, h * 0.1),
      Paint()..color = const Color(0xFFE0F2FE),
    );
    for (var i = 0; i < 3; i++) {
      canvas.drawCircle(
        Offset(w * (0.21 + i * 0.035), h * 0.175),
        2.2,
        Paint()..color = [const Color(0xFFF87171), const Color(0xFFFBBF24), const Color(0xFF34D399)][i],
      );
    }

    // Sidebar
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(w * 0.21, h * 0.27, w * 0.15, h * 0.37),
        const Radius.circular(3),
      ),
      Paint()..color = const Color(0xFFF1F5F9),
    );

    // Two KPI pills
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(w * 0.39, h * 0.27, w * 0.18, h * 0.13), const Radius.circular(3)),
      Paint()..color = const Color(0xFFEFF6FF),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(w * 0.60, h * 0.27, w * 0.19, h * 0.13), const Radius.circular(3)),
      Paint()..color = const Color(0xFFF5F3FF),
    );

    // Bar chart
    final bars = [0.42, 0.72, 0.56, 0.9, 0.68, 0.95];
    final barW = w * 0.042;
    for (var i = 0; i < bars.length; i++) {
      final bh = h * 0.2 * bars[i];
      final bx = w * (0.42 + i * 0.062);
      final by = h * 0.63 - bh;
      final r = Rect.fromLTWH(bx, by, barW, bh);
      canvas.drawRRect(
        RRect.fromRectAndRadius(r, const Radius.circular(2)),
        Paint()
          ..shader = LinearGradient(
            colors: i.isEven
                ? [const Color(0xFF19D5F2), const Color(0xFF0284C7)]
                : [const Color(0xFF853BFF), const Color(0xFF6366F1)],
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
          ).createShader(r),
      );
    }

    // Laptop base
    final basePath = Path()
      ..moveTo(w * 0.06, h * 0.76)
      ..lineTo(w * 0.94, h * 0.76)
      ..lineTo(w * 0.98, h * 0.85)
      ..lineTo(w * 0.02, h * 0.85)
      ..close();
    canvas.drawPath(basePath, Paint()..color = const Color(0xFFCBD5E1));
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(w * 0.42, h * 0.785, w * 0.16, h * 0.032), const Radius.circular(2)),
      Paint()..color = const Color(0xFF94A3B8),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _KisanFarmlandPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    final bg = RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(12));
    canvas.save();
    canvas.clipRRect(bg);

    // Sky
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = const LinearGradient(
          colors: [Color(0xFFDCFCE7), Color(0xFFF0FDF4)],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ).createShader(Offset.zero & size),
    );

    // Sun
    canvas.drawCircle(Offset(w * 0.8, h * 0.24), h * 0.15, Paint()..color = const Color(0xCCFEF08A));
    canvas.drawCircle(Offset(w * 0.8, h * 0.24), h * 0.095, Paint()..color = const Color(0xFFFDE047));

    // Clouds
    canvas.drawOval(Rect.fromLTWH(w * 0.14, h * 0.18, w * 0.24, h * 0.14), Paint()..color = Colors.white.withValues(alpha: 0.9));
    canvas.drawOval(Rect.fromLTWH(w * 0.22, h * 0.12, w * 0.18, h * 0.16), Paint()..color = Colors.white.withValues(alpha: 0.92));

    // Far hill
    final hill1 = Path()
      ..moveTo(0, h * 0.62)
      ..quadraticBezierTo(w * 0.3, h * 0.38, w * 0.62, h * 0.54)
      ..quadraticBezierTo(w * 0.84, h * 0.64, w, h * 0.48)
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();
    canvas.drawPath(
      hill1,
      Paint()
        ..shader = const LinearGradient(
          colors: [Color(0xFF86EFAC), Color(0xFF22C55E)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ).createShader(Offset.zero & size),
    );

    // Near hill
    final hill2 = Path()
      ..moveTo(0, h * 0.72)
      ..quadraticBezierTo(w * 0.36, h * 0.55, w * 0.7, h * 0.68)
      ..quadraticBezierTo(w * 0.88, h * 0.74, w, h * 0.64)
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();
    canvas.drawPath(
      hill2,
      Paint()
        ..shader = const LinearGradient(
          colors: [Color(0xFF4ADE80), Color(0xFF15803D)],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ).createShader(Offset.zero & size),
    );

    // Crop furrow lines
    final rowPaint = Paint()
      ..color = const Color(0x80BBF7D0)
      ..strokeWidth = 1.6
      ..style = PaintingStyle.stroke;
    for (final f in [0.78, 0.86, 0.94]) {
      final p = Path()
        ..moveTo(0, h * f)
        ..quadraticBezierTo(w * 0.48, h * (f - 0.11), w, h * (f + 0.02));
      canvas.drawPath(p, rowPaint);
    }

    // Stylized tractor
    final tx = w * 0.56;
    final ty = h * 0.5;
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(tx + 4, ty + 8, 28, 12), const Radius.circular(3)), Paint()..color = const Color(0xFF16A34A));
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(tx + 18, ty, 13, 10), const Radius.circular(2)), Paint()..color = const Color(0xFF15803D));
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(tx + 20, ty + 2, 9, 6), const Radius.circular(1.5)), Paint()..color = const Color(0xFFE0F2FE));
    canvas.drawCircle(Offset(tx + 27, ty + 21), 7.5, Paint()..color = const Color(0xFF1E293B));
    canvas.drawCircle(Offset(tx + 27, ty + 21), 3.6, Paint()..color = const Color(0xFFFDE047));
    canvas.drawCircle(Offset(tx + 8, ty + 23.5), 5.0, Paint()..color = const Color(0xFF1E293B));
    canvas.drawCircle(Offset(tx + 8, ty + 23.5), 2.2, Paint()..color = const Color(0xFFFDE047));

    // Sprout badge
    canvas.drawCircle(Offset(w * 0.18, h * 0.62), 11, Paint()..color = Colors.white.withValues(alpha: 0.92));
    canvas.drawArc(
      Rect.fromCenter(center: Offset(w * 0.18, h * 0.62), width: 10, height: 10),
      -math.pi * 0.9,
      math.pi * 1.1,
      false,
      Paint()
        ..color = const Color(0xFF16A34A)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..strokeCap = StrokeCap.round,
    );

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _JobsLaptopPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    canvas.drawOval(
      Rect.fromCenter(center: Offset(w * 0.52, h * 0.9), width: w * 0.78, height: h * 0.14),
      Paint()..color = const Color(0x88FDE68A),
    );

    canvas.save();
    canvas.translate(w * 0.5, h * 0.52);
    canvas.rotate(0.02);
    canvas.translate(-w * 0.5, -h * 0.52);

    final lid = RRect.fromRectAndRadius(
      Rect.fromLTWH(w * 0.14, h * 0.08, w * 0.72, h * 0.66),
      const Radius.circular(8),
    );
    canvas.drawRRect(
      lid,
      Paint()
        ..shader = const LinearGradient(
          colors: [Color(0xFF475569), Color(0xFF1E293B)],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ).createShader(lid.outerRect),
    );

    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(w * 0.175, h * 0.125, w * 0.65, h * 0.57), const Radius.circular(4)),
      Paint()..color = Colors.white,
    );
    canvas.drawRect(
      Rect.fromLTWH(w * 0.175, h * 0.125, w * 0.65, h * 0.1),
      Paint()..color = const Color(0xFFFEF3C7),
    );

    // "JOBS" text
    final tp = TextPainter(
      text: const TextSpan(
        text: 'JOBS',
        style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: Color(0xFF0F172A), letterSpacing: 1),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, Offset(w * 0.24, h * 0.3));

    // Placeholder search bars
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(w * 0.24, h * 0.49, w * 0.28, h * 0.05), const Radius.circular(3)), Paint()..color = const Color(0xFFFDE68A));
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(w * 0.24, h * 0.57, w * 0.22, h * 0.045), const Radius.circular(3)), Paint()..color = const Color(0xFFE2E8F0));

    // Magnifying glass
    final cx = w * 0.67;
    final cy = h * 0.42;
    canvas.drawCircle(Offset(cx, cy), h * 0.12, Paint()..color = const Color(0xFFEEF2FF));
    canvas.drawCircle(
      Offset(cx, cy),
      h * 0.12,
      Paint()
        ..color = const Color(0xFF4F46E5)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.2,
    );
    canvas.drawLine(
      Offset(cx + h * 0.085, cy + h * 0.085),
      Offset(cx + h * 0.17, cy + h * 0.17),
      Paint()
        ..color = const Color(0xFF4F46E5)
        ..strokeWidth = 3.6
        ..strokeCap = StrokeCap.round,
    );

    final basePath = Path()
      ..moveTo(w * 0.06, h * 0.76)
      ..lineTo(w * 0.94, h * 0.76)
      ..lineTo(w * 0.98, h * 0.85)
      ..lineTo(w * 0.02, h * 0.85)
      ..close();
    canvas.drawPath(basePath, Paint()..color = const Color(0xFFCBD5E1));
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
