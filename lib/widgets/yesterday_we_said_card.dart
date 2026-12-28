import 'package:flutter/material.dart';

import '../services/home_daily_service.dart';
import '../theme/app_theme.dart';

/// "Yesterday we said" — a small retrospective card that shows the
/// previous day's first line so the user feels tracked, not restarted.
///
/// Gap-aware copy. When the user opened the app yesterday:
///   header → "Yesterday we said"
///   footer → "Three new lines tomorrow"
/// When the user skipped 2+ days:
///   header → "Last time we said (N days ago)"
///   footer → "Noted."
/// The footer copy is deliberately minimal — the point is to
/// acknowledge, not to re-engage with a nudge.
///
/// Reads from the local SharedPreferences cache first (instant), then
/// falls back to Firestore for users who switched devices.
class YesterdayWeSaidCard extends StatefulWidget {
  const YesterdayWeSaidCard({super.key});

  @override
  State<YesterdayWeSaidCard> createState() => _YesterdayWeSaidCardState();
}

class _YesterdayWeSaidCardState extends State<YesterdayWeSaidCard> {
  Map<String, dynamic>? _previous;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    var found = await HomeDailyService.readPreviousFromLocal();
    found ??= await HomeDailyService.readPreviousFromFirestore();
    if (!mounted) return;
    setState(() {
      _previous = found;
      _loaded = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_loaded || _previous == null) return const SizedBox.shrink();

    final headline = (_previous!['headline'] ?? '').toString();
    final lines =
        (_previous!['lines'] as List? ?? const <dynamic>[]).cast<String>();
    final gap = (_previous!['gap'] as num?)?.toInt() ?? 1;
    if (headline.isEmpty && lines.isEmpty) return const SizedBox.shrink();

    final header = gap == 1
        ? 'Yesterday we said'
        : 'Last time we said ($gap days ago)';
    final footer = gap == 1 ? 'Three new lines tomorrow.' : 'Noted.';
    final firstLine = lines.isNotEmpty ? lines.first : headline;

    return Container(
      margin: const EdgeInsets.symmetric(vertical: 8),
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
      decoration: BoxDecoration(
        color: AppColors.surfaceLight.withOpacity(0.35),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: AppColors.divider.withOpacity(0.5),
          width: 0.5,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            header,
            style: const TextStyle(
              color: AppColors.textMuted,
              fontSize: 10.5,
              letterSpacing: 1.0,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            firstLine,
            style: TextStyle(
              color: AppColors.textPrimary.withOpacity(0.85),
              fontSize: 14,
              height: 1.35,
            ),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 6),
          Text(
            footer,
            style: const TextStyle(
              color: AppColors.textMuted,
              fontSize: 11,
              fontStyle: FontStyle.italic,
            ),
          ),
        ],
      ),
    );
  }
}
