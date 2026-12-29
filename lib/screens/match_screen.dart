import 'package:flutter/material.dart';
import '../theme/app_theme.dart';
import '../widgets/moksha_bottom_nav.dart';
import 'home_screen.dart';
import 'kundli_screen.dart';
import 'horoscope_screen.dart';
import 'palm_upload_screen.dart';
import 'guna_milan_screen.dart';

/// "Who should we match you with?" form — collects the partner's
/// birth details and hands off to the GunaMilan score screen.
/// Matches the RealPartner artboard.
///
/// The score screen is purely visual today (no backend) — the form
/// collects inputs for completeness and routes forward so the user
/// sees the whole flow. Matching logic goes behind the "Match our
/// charts" CTA once the server endpoint lands.
class MatchScreen extends StatefulWidget {
  const MatchScreen({super.key});

  @override
  State<MatchScreen> createState() => _MatchScreenState();
}

class _MatchScreenState extends State<MatchScreen> {
  final _name = TextEditingController(text: '');
  final _dob = TextEditingController(text: '');
  final _tob = TextEditingController(text: '');
  final _pob = TextEditingController(text: '');

  @override
  void dispose() {
    _name.dispose();
    _dob.dispose();
    _tob.dispose();
    _pob.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: MokshaBackground(
        highlightTop: 150,
        child: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _header(),
                      const SizedBox(height: 16),
                      Text(
                        'Who should we match you with?',
                        style: AppTypography.serif(const TextStyle(
                          fontSize: 34,
                          height: 1.14,
                          letterSpacing: -0.4,
                          color: AppColors.textPrimary,
                        )),
                      ),
                      const SizedBox(height: 12),
                      const Text(
                        'Guna Milan compares both Moons, so we need their birth details too.',
                        style: TextStyle(color: AppColors.textSecondary, fontSize: 15),
                      ),
                      const SizedBox(height: 26),
                      _field('Their name', _name),
                      const SizedBox(height: 18),
                      _field('Date of birth', _dob, hint: '2 December 1994'),
                      const SizedBox(height: 18),
                      _field('Time of birth', _tob, hint: '9:40 pm', trailing: 'Not sure?'),
                      const SizedBox(height: 18),
                      _field('Place of birth', _pob, hint: 'Jaipur, Rajasthan'),
                      const SizedBox(height: 18),
                      const Text(
                        'Please ask them before you add their details.',
                        style: TextStyle(color: AppColors.textSecondary, fontSize: 14),
                      ),
                      const SizedBox(height: 28),
                      SizedBox(
                        width: double.infinity,
                        height: 52,
                        child: ElevatedButton(
                          onPressed: () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => GunaMilanScreen(
                                partnerName: _name.text.trim().isEmpty ? 'Partner' : _name.text.trim(),
                              ),
                            ),
                          ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.gold,
                            foregroundColor: AppColors.onGold,
                            elevation: 0,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          child: const Text(
                            'Match our charts',
                            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              MokshaBottomNav(current: MokshaTab.match, onSelect: _onNav),
            ],
          ),
        ),
      ),
    );
  }

  Widget _header() {
    return SizedBox(
      height: 44,
      child: Row(
        children: [
          IconButton(
            iconSize: 22,
            icon: const Icon(Icons.chevron_left, color: AppColors.goldLight),
            onPressed: () {
              final nav = Navigator.of(context);
              if (nav.canPop()) {
                nav.pop();
              } else {
                nav.pushReplacement(MaterialPageRoute(builder: (_) => const HomeScreen()));
              }
            },
          ),
          const Expanded(
            child: Align(
              alignment: Alignment.centerRight,
              child: Padding(
                padding: EdgeInsets.only(right: 4),
                child: Text(
                  'Guna Milan',
                  style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _field(String label, TextEditingController c, {String? hint, String? trailing}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(label,
                  style: const TextStyle(fontSize: 13, color: AppColors.textSecondary)),
            ),
            if (trailing != null)
              Text(trailing,
                  style: const TextStyle(
                      fontSize: 13, color: AppColors.goldLight, fontWeight: FontWeight.w600)),
          ],
        ),
        const SizedBox(height: 5),
        TextField(
          controller: c,
          style: const TextStyle(color: AppColors.textPrimary, fontSize: 15),
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: const TextStyle(color: AppColors.textMuted),
            filled: true,
            fillColor: AppColors.surface,
            contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: const BorderSide(color: AppColors.divider),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: const BorderSide(color: AppColors.divider),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: const BorderSide(color: AppColors.gold),
            ),
          ),
        ),
      ],
    );
  }

  void _onNav(MokshaTab tab) {
    if (tab == MokshaTab.match) return;
    final nav = Navigator.of(context);
    Widget next;
    switch (tab) {
      case MokshaTab.home:
        if (nav.canPop()) { nav.pop(); return; }
        next = const HomeScreen();
        break;
      case MokshaTab.kundli:
        next = const KundliScreen();
        break;
      case MokshaTab.today:
        next = const HoroscopeScreen();
        break;
      case MokshaTab.palm:
        next = const PalmUploadScreen();
        break;
      case MokshaTab.match:
        return;
    }
    nav.pushReplacement(MaterialPageRoute(builder: (_) => next));
  }
}
