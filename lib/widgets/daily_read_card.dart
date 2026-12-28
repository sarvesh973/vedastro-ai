import 'package:flutter/material.dart';

import '../services/home_daily_service.dart';
import '../theme/app_theme.dart';
import 'glass_card.dart';
import 'moon_phase_image.dart';
import 'nakshatra_image.dart';

/// The Home screen's dynamic read: headline + three short lines, one
/// marked as "checkable by evening", plus a Mulank line and a Moon-
/// phase badge. Backed by [HomeDaily] from /home/daily.
///
/// Renders as one GlassCard so it reads as a single moment, not three
/// stacked chips. The checkable line gets a subtle leading indicator
/// (a thin vertical bar) that readers scan to in under a second.
class DailyReadCard extends StatelessWidget {
  const DailyReadCard({super.key, required this.data, this.onTap});

  final HomeDaily data;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final lines = data.lines;
    final checkable = data.checkableLine;
    final hasMoon = data.moonNakshatraNow.isNotEmpty;

    return GlassCard(
      onTap: onTap,
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (hasMoon)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _MoonBadge(
                sign: data.moonSignNow,
                nakshatra: data.moonNakshatraNow,
                illumination: data.moonIllumination,
                waxing: data.waxing,
              ),
            ),
          Text(
            data.headline,
            style: TextStyle(
              color: AppColors.textPrimary,
              fontSize: 19,
              fontWeight: FontWeight.w600,
              height: 1.25,
            ),
          ),
          const SizedBox(height: 14),
          for (int i = 0; i < lines.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _Line(text: lines[i], isCheckable: i == checkable),
            ),
          if (data.mulankToday.isNotEmpty) ...[
            const SizedBox(height: 4),
            _MulankStrip(text: data.mulankToday),
          ],
        ],
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line({required this.text, required this.isCheckable});
  final String text;
  final bool isCheckable;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Scannable indicator: filled bar on the checkable line,
        // outlined bullet on the others. Keeps weight light.
        Container(
          width: 3,
          height: 20,
          margin: const EdgeInsets.only(top: 2, right: 10),
          decoration: BoxDecoration(
            color: isCheckable
                ? AppColors.gold
                : AppColors.purpleAccent.withOpacity(0.35),
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        Expanded(
          child: Text(
            text,
            style: TextStyle(
              color: AppColors.textPrimary.withOpacity(0.92),
              fontSize: 15,
              height: 1.35,
            ),
          ),
        ),
      ],
    );
  }
}

class _MoonBadge extends StatelessWidget {
  const _MoonBadge({
    required this.sign,
    required this.nakshatra,
    required this.illumination,
    required this.waxing,
  });
  final String sign;
  final String nakshatra;
  final int? illumination;
  final bool waxing;

  @override
  Widget build(BuildContext context) {
    final label = [
      if (sign.isNotEmpty) sign,
      if (illumination != null) '${illumination}% ${waxing ? "waxing" : "waning"}',
    ].join(' · ');
    final phase = illumination != null
        ? phaseFromIllumination(illumination!.toDouble(), waxing)
        : MoonPhase.waxingCrescent;
    return Row(
      children: [
        if (nakshatra.isNotEmpty) ...[
          NakshatraImage(name: nakshatra, size: 22),
          const SizedBox(width: 8),
        ],
        MoonPhaseImage(phase: phase, size: 20),
        const SizedBox(width: 10),
        Flexible(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (nakshatra.isNotEmpty)
                Text(
                  nakshatra,
                  style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.3,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              if (label.isNotEmpty)
                Text(
                  label,
                  style: TextStyle(
                    color: AppColors.textSecondary.withOpacity(0.85),
                    fontSize: 10.5,
                    letterSpacing: 0.3,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _MulankStrip extends StatelessWidget {
  const _MulankStrip({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: AppColors.gold.withOpacity(0.08),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          Text(
            'Mulank',
            style: TextStyle(
              color: AppColors.gold,
              fontSize: 10,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.9,
            ),
          ),
          const SizedBox(width: 10),
          Flexible(
            child: Text(
              text,
              style: TextStyle(
                color: AppColors.textPrimary.withOpacity(0.88),
                fontSize: 13,
                fontStyle: FontStyle.italic,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
