import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import '../theme/app_theme.dart';
import '../services/storage_service.dart';
import 'login_screen.dart';
import 'user_details_screen.dart';

/// Moksha v2 Welcome. Single page, serif wordmark + three editorial
/// feature lines + a gold "Begin your chart" CTA. Matches the
/// RealWelcome artboard — no page carousel; the three features are
/// the pitch, each is one line, and the user moves on with a tap.
class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key});

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  // The language toggle here only sets the bootstrapping-UI language
  // — the real language picker is its own screen later in the flow
  // (LanguageSelectionScreen after birth-details). A user who
  // picks हिन्दी here gets a Hindi welcome, Hinglish auth copy, etc.
  String _lang = 'english';

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: MokshaBackground(
        highlightTop: 210,
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 28),
            child: Column(
              children: [
                _LanguageToggle(
                  value: _lang,
                  onChange: (v) => setState(() => _lang = v),
                ).animate().fadeIn(duration: 500.ms),
                const SizedBox(height: 52),

                // Devanagari mantra "मोक्ष"
                Text(
                  'मोक्ष',
                  textAlign: TextAlign.center,
                  style: AppTypography.hindi(const TextStyle(
                    fontSize: 76,
                    height: 1.25,
                    color: AppColors.gold,
                  )),
                ).animate().fadeIn(duration: 700.ms, delay: 150.ms),

                const SizedBox(height: 10),

                // Serif wordmark
                Text(
                  'Moksha',
                  textAlign: TextAlign.center,
                  style: AppTypography.serif(const TextStyle(
                    fontSize: 60,
                    height: 1.0,
                    letterSpacing: -1,
                    color: AppColors.textPrimary,
                  )),
                ).animate().fadeIn(duration: 500.ms, delay: 250.ms),

                const SizedBox(height: 12),

                // Italic tagline
                Text(
                  'align with dharma, awaken the soul',
                  textAlign: TextAlign.center,
                  style: AppTypography.serif(const TextStyle(
                    fontStyle: FontStyle.italic,
                    fontSize: 22,
                    height: 1.3,
                    color: AppColors.goldLight,
                  )),
                ).animate().fadeIn(duration: 500.ms, delay: 350.ms),

                const SizedBox(height: 60),

                // Three feature lines, each separated by a thin
                // gold-22% divider — matches the artifact's 15px
                // vertical padding rule.
                _FeatureRow(
                  title: 'Your Vedic chart, done right',
                  body: 'North Indian kundli, 16 divisional charts',
                ).animate().fadeIn(duration: 500.ms, delay: 450.ms),
                _FeatureRow(
                  title: 'Ask anything, answered from your chart',
                  body: 'Reads Brihat Parashara and Phaladeepika',
                ).animate().fadeIn(duration: 500.ms, delay: 550.ms),
                _FeatureRow(
                  title: 'Daily guidance, in three lines',
                  body: 'Written for your Rashi and Nakshatra',
                ).animate().fadeIn(duration: 500.ms, delay: 650.ms),

                const Spacer(),

                SizedBox(
                  width: double.infinity,
                  height: 52,
                  child: ElevatedButton(
                    onPressed: _begin,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.gold,
                      foregroundColor: AppColors.onGold,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                      elevation: 0,
                    ),
                    child: const Text(
                      'Begin your chart',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                    ),
                  ),
                ).animate().fadeIn(duration: 500.ms, delay: 750.ms),

                const SizedBox(height: 16),

                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Text(
                      'Have an account?',
                      style: TextStyle(color: AppColors.textSecondary, fontSize: 14),
                    ),
                    const SizedBox(width: 6),
                    GestureDetector(
                      onTap: _signIn,
                      child: const Padding(
                        padding: EdgeInsets.symmetric(vertical: 8, horizontal: 6),
                        child: Text(
                          'Sign in',
                          style: TextStyle(
                            color: AppColors.goldLight,
                            fontWeight: FontWeight.w600,
                            fontSize: 14,
                          ),
                        ),
                      ),
                    ),
                  ],
                ).animate().fadeIn(duration: 500.ms, delay: 800.ms),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _begin() async {
    // Mark onboarding complete AND persist the language choice so the
    // later LanguageSelectionScreen gate doesn't re-ask when English
    // was already picked here. A user who wants to switch later can
    // do so in Settings.
    await StorageService.setOnboardingComplete();
    await StorageService.setLanguagePreference(_lang);
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (_) => const UserDetailsScreen(fromOnboarding: true),
      ),
    );
  }

  Future<void> _signIn() async {
    await StorageService.setOnboardingComplete();
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => const LoginScreen()),
    );
  }
}

class _LanguageToggle extends StatelessWidget {
  const _LanguageToggle({required this.value, required this.onChange});
  final String value;
  final ValueChanged<String> onChange;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: AppColors.divider, width: 1),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _pill(label: 'English', active: value == 'english', onTap: () => onChange('english')),
          _pill(
            label: 'हिन्दी',
            active: value == 'hindi',
            onTap: () => onChange('hindi'),
            isDevanagari: true,
          ),
        ],
      ),
    );
  }

  Widget _pill({
    required String label,
    required bool active,
    required VoidCallback onTap,
    bool isDevanagari = false,
  }) {
    final style = TextStyle(
      fontSize: 14,
      fontWeight: active ? FontWeight.w600 : FontWeight.w400,
      color: active ? AppColors.onGold : AppColors.goldLight,
    );
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Container(
        constraints: const BoxConstraints(minWidth: 76),
        height: 40,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: active ? AppColors.gold : Colors.transparent,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(
          label,
          style: isDevanagari ? AppTypography.hindi(style) : style,
        ),
      ),
    );
  }
}

class _FeatureRow extends StatelessWidget {
  const _FeatureRow({required this.title, required this.body});
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 15),
      decoration: const BoxDecoration(
        border: Border(
          top: BorderSide(color: AppColors.divider, width: 1),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            body,
            style: const TextStyle(fontSize: 13, color: AppColors.textSecondary),
          ),
        ],
      ),
    );
  }
}
