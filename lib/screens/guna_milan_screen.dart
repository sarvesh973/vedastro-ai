import 'package:flutter/material.dart';
import '../theme/app_theme.dart';
import '../utils/artifact_images.dart';
import 'chat_screen.dart';

/// Ashtakoota / Guna Milan match score. Reflects RealGunaMilan:
/// swan hero, name + rashi/nakshatra row on each side of the total
/// score, serif headline, 8 koota rows with progress bars, and a
/// gold "Ask what this means for us" CTA that hands into Chat.
///
/// Scores are placeholder until the backend endpoint exists — this
/// screen's purpose today is to show the user what the Match flow
/// looks like so the Match bottom-nav tab has a real destination.
class GunaMilanScreen extends StatelessWidget {
  const GunaMilanScreen({
    super.key,
    this.partnerName = 'Partner',
    this.userName = 'You',
    this.total = 29.5,
  });

  final String partnerName;
  final String userName;
  final double total;

  // 8 ashtakoota rows: (label, got, max)
  static const _rows = [
    ('Varna', 1.0, 1),
    ('Vashya', 1.0, 2),
    ('Tara', 1.5, 3),
    ('Yoni', 2.0, 4),
    ('Graha', 3.0, 5),
    ('Gana', 6.0, 6),
    ('Bhakoot', 7.0, 7),
    ('Nadi', 8.0, 8),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: MokshaBackground(
        highlightTop: 180,
        child: SafeArea(
          child: Column(
            children: [
              _header(context),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(24, 10, 24, 100),
                  child: Column(
                    children: [
                      Container(
                        height: 160,
                        margin: const EdgeInsets.only(top: 14),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(16),
                          gradient: const RadialGradient(
                            colors: [Color(0x66D9472B), Color(0x1AD4A574), Color(0x00180C16)],
                          ),
                        ),
                        alignment: Alignment.center,
                        child: const SafeArtifactImage(
                          ArtifactImages.matchSwansLotus,
                          height: 150,
                          fit: BoxFit.contain,
                          semanticLabel:
                              'Two white swans facing each other over a red lotus',
                        ),
                      ),
                      const SizedBox(height: 16),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Column(
                              children: [
                                Text(userName,
                                    style: const TextStyle(
                                        fontSize: 17, fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
                                const Text('Taurus\nRohini',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(fontSize: 13, color: AppColors.textSecondary, height: 1.3)),
                              ],
                            ),
                          ),
                          SizedBox(
                            width: 104,
                            child: Column(
                              children: [
                                Text(
                                  total.toStringAsFixed(1),
                                  style: AppTypography.serif(const TextStyle(
                                    fontSize: 44,
                                    height: 1.0,
                                    color: AppColors.goldLight,
                                  )),
                                ),
                                const Text('out of 36',
                                    style: TextStyle(fontSize: 13, color: AppColors.textSecondary)),
                              ],
                            ),
                          ),
                          Expanded(
                            child: Column(
                              children: [
                                Text(partnerName,
                                    style: const TextStyle(
                                        fontSize: 17, fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
                                const Text('Scorpio\nAnuradha',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(fontSize: 13, color: AppColors.textSecondary, height: 1.3)),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 26),
                      Text(
                        'Opposite signs that balance. Guna Milan says yes. Look at Mangal Dosha together, too.',
                        textAlign: TextAlign.center,
                        style: AppTypography.serif(const TextStyle(
                          fontSize: 25,
                          height: 1.2,
                          letterSpacing: -0.2,
                          color: AppColors.textPrimary,
                        )),
                      ),
                      const SizedBox(height: 22),
                      _kootaGrid(),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 28),
                child: SizedBox(
                  width: double.infinity,
                  height: 52,
                  child: ElevatedButton(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => const ChatScreen()),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.gold,
                      foregroundColor: AppColors.onGold,
                      elevation: 0,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                    child: const Text('Ask what this means for us',
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _header(BuildContext context) {
    return SizedBox(
      height: 44,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Row(
          children: [
            IconButton(
              iconSize: 22,
              padding: EdgeInsets.zero,
              icon: const Icon(Icons.chevron_left, color: AppColors.goldLight),
              onPressed: () => Navigator.of(context).maybePop(),
            ),
            const Expanded(
              child: Column(
                children: [
                  Text('Guna Milan',
                      style: TextStyle(
                          fontSize: 16, fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
                  Text('Ashtakoota matching',
                      style: TextStyle(fontSize: 13, color: AppColors.textSecondary)),
                ],
              ),
            ),
            const SizedBox(width: 24),
          ],
        ),
      ),
    );
  }

  Widget _kootaGrid() {
    // 4 rows of 2.
    final rows = <Widget>[];
    for (var i = 0; i < _rows.length; i += 2) {
      rows.add(
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: _kootaCell(_rows[i])),
            const SizedBox(width: 24),
            Expanded(child: _kootaCell(_rows[i + 1])),
          ],
        ),
      );
    }
    return Column(children: rows);
  }

  Widget _kootaCell((String, double, int) row) {
    final (label, got, max) = row;
    final frac = got / max;
    return Container(
      padding: const EdgeInsets.only(top: 8, bottom: 9),
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: AppColors.divider, width: 1)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(label,
                    style: const TextStyle(fontSize: 14, color: AppColors.textSecondary)),
              ),
              RichText(
                text: TextSpan(
                  children: [
                    TextSpan(
                      text: got.toStringAsFixed(got == got.toInt() ? 0 : 1),
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    TextSpan(
                      text: ' / $max',
                      style: const TextStyle(fontSize: 14, color: AppColors.textSecondary),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(2),
            child: SizedBox(
              height: 3,
              child: Stack(
                children: [
                  Container(color: AppColors.surfaceLight),
                  FractionallySizedBox(
                    widthFactor: frac.clamp(0.0, 1.0),
                    child: Container(color: AppColors.gold),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
