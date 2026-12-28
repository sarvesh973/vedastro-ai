import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Symbolic visual for a given nakshatra, drawn with CustomPaint.
///
/// This is placeholder art: 27 hand-drawn nakshatra illustrations
/// would have been the right call, but the pipeline (lookup by name,
/// sizing, label placement, fallback for an unknown string) matters
/// more right now than the pixels. Each nakshatra gets:
///
///   - a deterministic "star pattern" — the classical count of stars
///     in the nakshatra, laid out procedurally on a seeded random
///     grid so every run draws the same thing;
///   - a muted gold tint with a soft outer glow;
///   - the nakshatra name below (when [showLabel] is true).
///
/// Swap each nakshatra's painter for proper SVG art later without
/// changing the call sites — this widget keeps the API.
class NakshatraImage extends StatelessWidget {
  const NakshatraImage({
    super.key,
    required this.name,
    this.size = 72,
    this.showLabel = false,
  });

  final String name;
  final double size;
  final bool showLabel;

  /// Traditional star counts per nakshatra. Used only for the
  /// placeholder symbol — not a chart-calculation input. Sourced
  /// from classical texts (Brihat Samhita; Surya Siddhanta).
  static const Map<String, int> _starCount = {
    'Ashwini': 3,
    'Bharani': 3,
    'Krittika': 6,     // the Pleiades, famously ~6 visible
    'Rohini': 5,
    'Mrigashira': 3,
    'Ardra': 1,
    'Punarvasu': 4,
    'Pushya': 3,
    'Ashlesha': 5,
    'Magha': 5,
    'Purva Phalguni': 2,
    'Uttara Phalguni': 2,
    'Hasta': 5,
    'Chitra': 1,
    'Swati': 1,
    'Vishakha': 4,
    'Anuradha': 4,
    'Jyeshtha': 3,
    'Mula': 11,
    'Purva Ashadha': 2,
    'Uttara Ashadha': 2,
    'Shravana': 3,
    'Dhanishta': 4,
    'Shatabhisha': 100, // "the hundred-healer" — capped visually at 7
    'Purva Bhadrapada': 2,
    'Uttara Bhadrapada': 2,
    'Revati': 32,       // rendered as a scatter, capped at 7
  };

  @override
  Widget build(BuildContext context) {
    final count = (_starCount[name] ?? 3).clamp(1, 7);
    // Hash the name so every build of a given nakshatra draws the
    // exact same star layout — users shouldn't see the pattern
    // reshuffle between app opens.
    final seed = name.codeUnits.fold<int>(0, (a, c) => (a * 31 + c) & 0xffff);
    final glyph = SizedBox(
      width: size,
      height: size,
      child: CustomPaint(painter: _NakshatraPainter(count: count, seed: seed)),
    );
    if (!showLabel) return glyph;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        glyph,
        const SizedBox(height: 6),
        Text(
          name,
          style: const TextStyle(
            color: AppColors.textPrimary,
            fontSize: 12,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.3,
          ),
        ),
      ],
    );
  }
}

class _NakshatraPainter extends CustomPainter {
  _NakshatraPainter({required this.count, required this.seed});
  final int count;
  final int seed;

  @override
  void paint(Canvas canvas, Size size) {
    final r = math.min(size.width, size.height) / 2;
    final center = Offset(size.width / 2, size.height / 2);

    // Outer disc — a dim night field so the stars pop.
    canvas.drawCircle(
      center,
      r,
      Paint()..color = AppColors.surfaceLight.withOpacity(0.4),
    );
    canvas.drawCircle(
      center,
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = AppColors.goldLight.withOpacity(0.18),
    );

    // Star positions: seeded random around the disc, pushed toward
    // edge-biased radii so they don't all pile in the center.
    final rng = math.Random(seed);
    final positions = <Offset>[];
    for (int i = 0; i < count; i++) {
      final angle = rng.nextDouble() * math.pi * 2;
      final radius = (0.25 + rng.nextDouble() * 0.6) * r;
      positions.add(Offset(
        center.dx + radius * math.cos(angle),
        center.dy + radius * math.sin(angle),
      ));
    }

    // Faint connecting lines between adjacent stars — reads as a
    // constellation rather than scattered dots.
    final link = Paint()
      ..color = AppColors.goldLight.withOpacity(0.25)
      ..strokeWidth = 0.6;
    for (int i = 0; i + 1 < positions.length; i++) {
      canvas.drawLine(positions[i], positions[i + 1], link);
    }

    // Stars themselves: small core + soft glow.
    final glow = Paint()
      ..color = AppColors.goldLight.withOpacity(0.55)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.5);
    final core = Paint()..color = AppColors.goldLight;
    for (final p in positions) {
      canvas.drawCircle(p, 2.6, glow);
      canvas.drawCircle(p, 1.3, core);
    }
  }

  @override
  bool shouldRepaint(_NakshatraPainter old) =>
      old.count != count || old.seed != seed;
}
