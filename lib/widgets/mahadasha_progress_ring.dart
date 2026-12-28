import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Circular progress ring showing how far through the current
/// Vimshottari Mahadasha the user is.
///
/// Reads start + end dates from the server's /chart response
/// (`dasha.mahadashaStartLong`, `dasha.mahadashaEndLong`). Progress is
/// (now - start) / (end - start), clamped 0..1. When the dates are
/// missing — some old cached charts predate the start field — the
/// widget falls back to a Vimshottari-years lookup so the ring still
/// renders rather than disappearing.
///
/// Compact: fits in a 160×160 slot with the planet name + years
/// remaining stacked in the center. Designed to sit at the top of
/// the dasha card, with the three-row Maha/Antar/Pratyantar details
/// underneath.
class MahadashaProgressRing extends StatelessWidget {
  const MahadashaProgressRing({
    super.key,
    required this.planet,
    this.startIso,
    this.endIso,
    this.diameter = 160,
  });

  /// Planet ruling the current mahadasha — "Jupiter", "Saturn", ...
  final String planet;

  /// Start of the mahadasha as returned by the server
  /// (`dasha.mahadashaStartLong`, ISO-8601). May be null on older
  /// cached charts; the widget falls back to the fixed Vimshottari
  /// length for the planet when so.
  final String? startIso;

  /// End of the mahadasha — `dasha.mahadashaEndLong`.
  final String? endIso;

  /// Outer diameter in logical pixels.
  final double diameter;

  /// Vimshottari mahadasha lengths (years). Classical, invariant.
  static const Map<String, int> _lengthYears = {
    'Sun': 6, 'Moon': 10, 'Mars': 7, 'Rahu': 18, 'Jupiter': 16,
    'Saturn': 19, 'Mercury': 17, 'Ketu': 7, 'Venus': 20,
  };

  (DateTime? start, DateTime? end, double progress) _resolveWindow() {
    final end = _parseIso(endIso);
    var start = _parseIso(startIso);
    if (end == null) return (null, null, 0);

    // Fallback: infer start from end minus the planet's fixed length.
    if (start == null) {
      final years = _lengthYears[planet];
      if (years == null) return (null, end, 0);
      start = DateTime(end.year - years, end.month, end.day);
    }

    final now = DateTime.now();
    final total = end.difference(start).inSeconds;
    if (total <= 0) return (start, end, 1);
    final elapsed = now.difference(start).inSeconds;
    final p = elapsed / total;
    return (start, end, p.clamp(0.0, 1.0));
  }

  static DateTime? _parseIso(String? s) {
    if (s == null || s.isEmpty) return null;
    try {
      return DateTime.parse(s).toLocal();
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final (start, end, progress) = _resolveWindow();
    final remaining = _formatRemaining(end);

    return SizedBox(
      width: diameter,
      height: diameter,
      child: CustomPaint(
        painter: _RingPainter(progress: progress),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                planet,
                style: const TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.3,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                'Mahadasha',
                style: TextStyle(
                  color: AppColors.textSecondary.withOpacity(0.75),
                  fontSize: 10.5,
                  letterSpacing: 1.2,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              if (remaining != null)
                Text(
                  remaining,
                  style: const TextStyle(
                    color: AppColors.gold,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                  ),
                )
              else
                const SizedBox.shrink(),
              if (start != null && end != null) ...[
                const SizedBox(height: 4),
                Text(
                  '${_fmtShortDate(start)} → ${_fmtShortDate(end)}',
                  style: TextStyle(
                    color: AppColors.textMuted.withOpacity(0.85),
                    fontSize: 9.5,
                    letterSpacing: 0.3,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  static String? _formatRemaining(DateTime? end) {
    if (end == null) return null;
    final now = DateTime.now();
    if (!end.isAfter(now)) return 'ended';
    final days = end.difference(now).inDays;
    if (days < 1) return 'ends today';
    if (days < 30) return '$days days left';
    final months = (days / 30.4375).floor();
    if (months < 12) return '$months mo left';
    final years = months ~/ 12;
    final extraMonths = months % 12;
    if (extraMonths == 0) return '$years yr left';
    return '$years yr $extraMonths mo left';
  }

  static String _fmtShortDate(DateTime d) {
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];
    return '${months[d.month - 1]} ${d.year}';
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter({required this.progress});
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 9.0;
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (math.min(size.width, size.height) - stroke) / 2;

    // Track: dim ring. Full circle, drawn first so the active arc
    // paints on top.
    final track = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..color = AppColors.divider;
    canvas.drawCircle(center, radius, track);

    if (progress <= 0) return;

    // Active arc: gold gradient, starts at 12 o'clock and sweeps clockwise.
    final sweep = 2 * math.pi * progress;
    final arc = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..shader = SweepGradient(
        startAngle: -math.pi / 2,
        endAngle: -math.pi / 2 + sweep,
        colors: const [AppColors.gold, AppColors.goldLight],
      ).createShader(Rect.fromCircle(center: center, radius: radius));
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      -math.pi / 2,
      sweep,
      false,
      arc,
    );

    // Little ending-pip so the user can see exactly where "now" sits
    // on the ring — a small glow dot at the head of the arc. Reads
    // as a time cursor without needing a label.
    final headAngle = -math.pi / 2 + sweep;
    final pipCenter = Offset(
      center.dx + radius * math.cos(headAngle),
      center.dy + radius * math.sin(headAngle),
    );
    final pipGlow = Paint()
      ..color = AppColors.goldLight.withOpacity(0.55)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4);
    canvas.drawCircle(pipCenter, stroke / 1.4, pipGlow);
    final pipCore = Paint()..color = AppColors.goldLight;
    canvas.drawCircle(pipCenter, stroke / 2.6, pipCore);
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.progress != progress;
}
