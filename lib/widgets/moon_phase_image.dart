import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Which of the 8 traditional phases the Moon is in right now.
///
/// Derived from a (illumination%, waxing/waning) pair returned by the
/// /home/daily meta.facts block, so the enum stays stable even if we
/// later refine how the server computes illumination. Order matches
/// the lunar month: new → waxing crescent → first quarter → waxing
/// gibbous → full → waning gibbous → last quarter → waning crescent.
enum MoonPhase {
  newMoon,
  waxingCrescent,
  firstQuarter,
  waxingGibbous,
  full,
  waningGibbous,
  lastQuarter,
  waningCrescent,
}

MoonPhase phaseFromIllumination(double illuminationPct, bool waxing) {
  final i = illuminationPct.clamp(0, 100).toDouble();
  if (i < 3) return MoonPhase.newMoon;
  if (i > 97) return MoonPhase.full;
  if (waxing) {
    if (i < 45) return MoonPhase.waxingCrescent;
    if (i < 55) return MoonPhase.firstQuarter;
    return MoonPhase.waxingGibbous;
  } else {
    if (i > 55) return MoonPhase.waningGibbous;
    if (i > 45) return MoonPhase.lastQuarter;
    return MoonPhase.waningCrescent;
  }
}

/// Visual of the Moon phase, drawn with CustomPaint (no assets).
///
/// Avoids shipping 8 SVGs for a shape that's two overlapping circles
/// — and avoids an SVG renderer dependency. Palette borrowed from
/// the moon-badge in the DailyReadCard so the two read as the same
/// Moon across the screen.
class MoonPhaseImage extends StatelessWidget {
  const MoonPhaseImage({
    super.key,
    required this.phase,
    this.size = 56,
    this.showLabel = false,
  });

  final MoonPhase phase;
  final double size;
  final bool showLabel;

  @override
  Widget build(BuildContext context) {
    final glyph = SizedBox(
      width: size,
      height: size,
      child: CustomPaint(painter: _MoonPainter(phase: phase)),
    );
    if (!showLabel) return glyph;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        glyph,
        const SizedBox(height: 6),
        Text(
          _label(phase),
          style: TextStyle(
            color: AppColors.textSecondary.withOpacity(0.9),
            fontSize: 11,
            letterSpacing: 0.4,
          ),
        ),
      ],
    );
  }

  static String _label(MoonPhase p) {
    switch (p) {
      case MoonPhase.newMoon:         return 'New Moon';
      case MoonPhase.waxingCrescent:  return 'Waxing crescent';
      case MoonPhase.firstQuarter:    return 'First quarter';
      case MoonPhase.waxingGibbous:   return 'Waxing gibbous';
      case MoonPhase.full:            return 'Full Moon';
      case MoonPhase.waningGibbous:   return 'Waning gibbous';
      case MoonPhase.lastQuarter:     return 'Last quarter';
      case MoonPhase.waningCrescent:  return 'Waning crescent';
    }
  }
}

class _MoonPainter extends CustomPainter {
  _MoonPainter({required this.phase});
  final MoonPhase phase;

  @override
  void paint(Canvas canvas, Size size) {
    final r = math.min(size.width, size.height) / 2;
    final center = Offset(size.width / 2, size.height / 2);

    // Night-sky disc behind the Moon so the shadow side still reads
    // as "there's a Moon here, partly unlit" rather than a crescent
    // floating in void.
    final disc = Paint()
      ..color = AppColors.background.withOpacity(0.0);
    canvas.drawCircle(center, r, disc);

    // Lit colour — soft goldLight. Dim side is near-background.
    const lit = AppColors.goldLight;
    final shadow = AppColors.surfaceLight;

    switch (phase) {
      case MoonPhase.newMoon:
        // Full dark disc with a hairline ring so it isn't invisible.
        canvas.drawCircle(center, r, Paint()..color = shadow);
        canvas.drawCircle(
          center,
          r,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1
            ..color = AppColors.textMuted.withOpacity(0.5),
        );
        break;
      case MoonPhase.full:
        _softGlow(canvas, center, r);
        canvas.drawCircle(center, r, Paint()..color = lit);
        break;
      case MoonPhase.firstQuarter:
        // Lit on the RIGHT half (classical waxing convention).
        canvas.drawCircle(center, r, Paint()..color = shadow);
        canvas.drawPath(_halfPath(center, r, right: true), Paint()..color = lit);
        break;
      case MoonPhase.lastQuarter:
        // Lit on the LEFT half.
        canvas.drawCircle(center, r, Paint()..color = shadow);
        canvas.drawPath(_halfPath(center, r, right: false), Paint()..color = lit);
        break;
      case MoonPhase.waxingCrescent:
        _crescent(canvas, center, r, litOnRight: true, gibbous: false);
        break;
      case MoonPhase.waningCrescent:
        _crescent(canvas, center, r, litOnRight: false, gibbous: false);
        break;
      case MoonPhase.waxingGibbous:
        _crescent(canvas, center, r, litOnRight: true, gibbous: true);
        break;
      case MoonPhase.waningGibbous:
        _crescent(canvas, center, r, litOnRight: false, gibbous: true);
        break;
    }
  }

  // Half-moon path: a half-disc on the chosen side.
  Path _halfPath(Offset c, double r, {required bool right}) {
    final rect = Rect.fromCircle(center: c, radius: r);
    final p = Path();
    if (right) {
      p.moveTo(c.dx, c.dy - r);
      p.arcTo(rect, -math.pi / 2, math.pi, false);
    } else {
      p.moveTo(c.dx, c.dy - r);
      p.arcTo(rect, -math.pi / 2, -math.pi, false);
    }
    p.close();
    return p;
  }

  // Crescent and gibbous are both "disc ∩ second disc" shapes — the
  // second disc's horizontal offset decides thinness. Negative offset
  // for crescent, positive for gibbous; sign flips for waning.
  void _crescent(Canvas canvas, Offset c, double r,
      {required bool litOnRight, required bool gibbous}) {
    canvas.drawCircle(c, r, Paint()..color = AppColors.surfaceLight);
    final moonRect = Rect.fromCircle(center: c, radius: r);
    // Lit disc fully covers the moon, then we subtract a shifted
    // disc to carve out the shadow side. Offset magnitude ≈ 0.75 r
    // for a comfortable crescent, 0.35 r for gibbous.
    final shift = (gibbous ? 0.35 : 0.75) * r * (litOnRight ? -1 : 1);
    final clipDisc = Path()
      ..addOval(Rect.fromCircle(
        center: Offset(c.dx + shift, c.dy),
        radius: r,
      ));
    final moonDisc = Path()..addOval(moonRect);
    final lit = gibbous
        ? Path.combine(PathOperation.difference, moonDisc, clipDisc)
        : Path.combine(PathOperation.difference, moonDisc, clipDisc);
    canvas.drawPath(
      lit,
      Paint()..color = AppColors.goldLight,
    );
  }

  void _softGlow(Canvas canvas, Offset center, double r) {
    canvas.drawCircle(
      center,
      r * 1.08,
      Paint()
        ..color = AppColors.goldLight.withOpacity(0.18)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
    );
  }

  @override
  bool shouldRepaint(_MoonPainter old) => old.phase != phase;
}
