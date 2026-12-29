import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../config/api_config.dart';
import '../models/user_profile.dart';
import '../providers/providers.dart';
import '../services/ai_service.dart';
import '../theme/app_theme.dart';
import '../theme/m_page_route.dart';
import '../utils/artifact_images.dart';
import '../widgets/mahadasha_progress_ring.dart';
import 'home_screen.dart';

/// First-launch reveal of the user's chart facts, shown exactly once
/// right after the user completes their profile. Four tiles fade in
/// sequentially — Lagna, Moon sign (Rashi), Nakshatra, current
/// Mahadasha (with the progress ring widget we built for Kundli) —
/// then a single CTA takes them to Home.
///
/// Gated by [kFirstInsightShownKey] in SharedPreferences. HomeScreen
/// consults the flag on first frame and routes here if not yet set.
///
/// The reveal is deliberately quiet: no celebration confetti, no
/// "unlock" framing. The chart is simply laid out and the user is
/// let in. The design intent is "told a true thing about me", not
/// "given a prize".
class FirstInsightScreen extends ConsumerStatefulWidget {
  const FirstInsightScreen({super.key});

  static const kFirstInsightShownKey = 'moksha_first_insight_shown_v1';

  /// Has the first-insight reveal been shown for this install?
  /// HomeScreen reads this on first frame; the screen itself sets
  /// the flag when the user presses Continue.
  static Future<bool> hasBeenShown() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool(kFirstInsightShownKey) ?? false;
    } catch (_) {
      // On storage failure, err toward "shown" so a broken device
      // doesn't force the user through the reveal every launch.
      return true;
    }
  }

  static Future<void> markShown() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(kFirstInsightShownKey, true);
    } catch (_) {}
  }

  @override
  ConsumerState<FirstInsightScreen> createState() =>
      _FirstInsightScreenState();
}

class _FirstInsightScreenState extends ConsumerState<FirstInsightScreen> {
  Map<String, dynamic>? _chart;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadChart());
  }

  Future<void> _loadChart() async {
    final profile = ref.read(userProfileProvider);
    if (profile == null) {
      setState(() {
        _loading = false;
        _error = 'profile missing';
      });
      return;
    }
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) throw Exception('not signed in');
      final url = Uri.parse('${ApiConfig.cloudFunctionBaseUrl}/chart');
      final resp = await http
          .post(url,
              headers: {
                'Content-Type': 'application/json',
                'Authorization': 'Bearer ${await user.getIdToken()}',
              },
              body: jsonEncode({
                'birthDate': profile.dobFormatted,
                'birthTime': profile.timeOfBirth ?? '',
                ...AiService.coordsOf(profile),
              }))
          .timeout(const Duration(seconds: 30));
      if (resp.statusCode != 200) {
        throw Exception('chart HTTP ${resp.statusCode}');
      }
      final data = jsonDecode(resp.body) as Map<String, dynamic>;
      if (!mounted) return;
      setState(() {
        _chart = data;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString();
      });
    }
  }

  Future<void> _continue() async {
    await FirstInsightScreen.markShown();
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      MPageRoute(page: const HomeScreen()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(userProfileProvider);
    return Scaffold(
      body: MokshaBackground(
        highlightTop: 150,
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(22, 24, 22, 24),
            child: _loading
                ? _buildLoading(profile)
                : _error != null
                    ? _buildError()
                    : _buildReveal(profile),
          ),
        ),
      ),
    );
  }

  Widget _buildLoading(UserProfile? profile) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Text(
          profile != null ? 'Reading your sky, ${profile.name}...' : 'Reading your sky...',
          style: const TextStyle(
            color: AppColors.textPrimary,
            fontSize: 20,
            fontWeight: FontWeight.w500,
          ),
        ),
        const SizedBox(height: 24),
        const SizedBox(
          width: 36,
          height: 36,
          child: CircularProgressIndicator(
            strokeWidth: 2,
            valueColor: AlwaysStoppedAnimation(AppColors.gold),
          ),
        ),
      ],
    );
  }

  Widget _buildError() {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'We couldn\'t read your chart right now.',
          style: TextStyle(
            color: AppColors.textPrimary,
            fontSize: 20,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 12),
        const Text(
          'You can continue to the app — we\'ll try again from the Kundli tab.',
          style: TextStyle(
              color: AppColors.textSecondary, fontSize: 14, height: 1.4),
        ),
        const Spacer(),
        _ContinueButton(onPressed: _continue, label: 'Continue to Moksha'),
      ],
    );
  }

  Widget _buildReveal(UserProfile? profile) {
    final chart = _chart!;
    final moon = (chart['planets'] as Map?)?['Moon'] as Map<String, dynamic>?;
    final asc = chart['ascendant'] as Map<String, dynamic>?;
    final dasha = chart['dasha'] as Map<String, dynamic>? ?? const {};

    final lagna = asc?['sign']?.toString() ?? asc?['rashiName']?.toString() ?? '—';
    final rashi = moon?['rashiName']?.toString() ?? '—';
    final nakshatra = chart['birthNakshatra']?.toString()
        ?? moon?['nakshatra']?.toString() ?? '—';
    final maha = dasha['mahadasha']?.toString() ?? 'Unknown';
    final mahaStart = dasha['mahadashaStartLong']?.toString();
    final mahaEnd = dasha['mahadashaEndLong']?.toString();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Your first reading',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: AppColors.gold,
            fontSize: 14,
            fontWeight: FontWeight.w500,
          ),
        ).animate().fadeIn(duration: 500.ms),
        const SizedBox(height: 8),
        Text(
          profile != null
              ? 'Here is the start of your chart, ${profile.name}.'
              : 'Here is the start of your chart.',
          style: AppTypography.serif(const TextStyle(
            color: AppColors.textPrimary,
            fontSize: 30,
            height: 1.14,
            letterSpacing: -0.4,
          )),
        ).animate().fadeIn(delay: 150.ms, duration: 500.ms),
        const SizedBox(height: 18),
        const _GrahaCluster().animate().fadeIn(delay: 250.ms, duration: 600.ms),
        const SizedBox(height: 16),
        Expanded(
          child: ListView(
            padding: EdgeInsets.zero,
            children: [
              _Tile(
                label: 'Lagna',
                value: lagna,
                sub: 'your rising sign — the mask you lead with',
                index: 0,
              ),
              const SizedBox(height: 12),
              _Tile(
                label: 'Rashi',
                value: rashi,
                sub: 'your Moon sign — the self you feel',
                index: 1,
              ),
              const SizedBox(height: 12),
              _Tile(
                label: 'Nakshatra',
                value: nakshatra,
                sub: 'the lunar mansion you were born under',
                index: 2,
              ),
              const SizedBox(height: 24),
              if (maha != 'Unknown')
                Center(
                  child: MahadashaProgressRing(
                    planet: maha,
                    startIso: mahaStart,
                    endIso: mahaEnd,
                  ),
                )
                    .animate()
                    .fadeIn(delay: 750.ms, duration: 700.ms)
                    .scale(
                      begin: const Offset(0.92, 0.92),
                      end: const Offset(1, 1),
                      delay: 750.ms,
                      duration: 700.ms,
                      curve: Curves.easeOutCubic,
                    ),
              const SizedBox(height: 18),
              Center(
                child: Text(
                  'A lot more waits inside.',
                  style: AppTypography.serif(const TextStyle(
                    color: AppColors.goldLight,
                    fontStyle: FontStyle.italic,
                    fontSize: 16,
                  )),
                ).animate().fadeIn(delay: 1100.ms, duration: 600.ms),
              ),
              const SizedBox(height: 24),
            ],
          ),
        ),
        _ContinueButton(onPressed: _continue, label: 'See my full kundli')
            .animate()
            .fadeIn(delay: 1300.ms, duration: 500.ms),
      ],
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({
    required this.label,
    required this.value,
    required this.sub,
    required this.index,
  });
  final String label;
  final String value;
  final String sub;
  final int index;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.divider),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          SizedBox(
            width: 92,
            child: Text(
              label.toUpperCase(),
              style: const TextStyle(
                color: AppColors.goldLight,
                fontSize: 10,
                letterSpacing: 2,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  value,
                  style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  sub,
                  style: const TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 12,
                    height: 1.3,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    )
        .animate()
        .fadeIn(delay: (350 + index * 200).ms, duration: 500.ms)
        .slideY(
          begin: 0.2,
          end: 0,
          delay: (350 + index * 200).ms,
          duration: 500.ms,
          curve: Curves.easeOutCubic,
        );
  }
}

class _ContinueButton extends StatelessWidget {
  const _ContinueButton({required this.onPressed, required this.label});
  final VoidCallback onPressed;
  final String label;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      height: 50,
      child: ElevatedButton(
        onPressed: onPressed,
        style: ElevatedButton.styleFrom(
          backgroundColor: AppColors.gold,
          foregroundColor: AppColors.onGold,
          elevation: 0,
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14)),
        ),
        child: Text(
          label,
          style: const TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

/// RealFirstInsight hero — five grahas (Saturn, Mars, Sun, Mercury, Ketu)
/// arranged in a compact cluster above the chart tiles.
class _GrahaCluster extends StatelessWidget {
  const _GrahaCluster();

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 136,
      child: Stack(
        alignment: Alignment.center,
        children: const [
          Positioned(
            left: 0,
            top: 40,
            child: SafeArtifactImage(
              ArtifactImages.grahaSaturn,
              width: 68,
              height: 68,
              semanticLabel: 'Saturn',
            ),
          ),
          Positioned(
            left: 54,
            top: 4,
            child: SafeArtifactImage(
              ArtifactImages.grahaMars,
              width: 50,
              height: 50,
              semanticLabel: 'Mars',
            ),
          ),
          Positioned(
            left: 72,
            top: 24,
            child: SafeArtifactImage(
              ArtifactImages.grahaSun,
              width: 94,
              height: 94,
              semanticLabel: 'Sun',
            ),
          ),
          Positioned(
            right: 50,
            top: 12,
            child: SafeArtifactImage(
              ArtifactImages.grahaMercury,
              width: 38,
              height: 38,
              semanticLabel: 'Mercury',
            ),
          ),
          Positioned(
            right: 8,
            top: 54,
            child: SafeArtifactImage(
              ArtifactImages.grahaKetu,
              width: 58,
              height: 58,
              semanticLabel: 'Ketu',
            ),
          ),
        ],
      ),
    );
  }
}
