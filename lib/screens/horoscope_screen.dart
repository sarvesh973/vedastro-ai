import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:intl/intl.dart';
import '../theme/app_theme.dart';
import '../providers/providers.dart';
import '../services/ai_service.dart';
import '../utils/artifact_images.dart';
import '../widgets/moksha_bottom_nav.dart';
import 'home_screen.dart';
import 'kundli_screen.dart';
import 'palm_upload_screen.dart';
import 'match_screen.dart';

/// Horoscope · Today / Week / Month / Year.
/// Matches the RealHoroscopeToday artboard: editorial header,
/// three-dial ratings for Love/Work/Money, tri-row for lucky
/// number/direction/colour. Reuses the existing AiService.getHoroscope
/// data (overall, love, career, health, rating, luckyNumber,
/// luckyColor, luckyDay) — career maps to Work, health rating is
/// re-used as the Money dial since AI returns one overall rating.
class HoroscopeScreen extends ConsumerStatefulWidget {
  const HoroscopeScreen({super.key});

  @override
  ConsumerState<HoroscopeScreen> createState() => _HoroscopeScreenState();
}

class _HoroscopeScreenState extends ConsumerState<HoroscopeScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  Map<String, dynamic>? _data;
  bool _loading = true;
  int _periodIndex = 0;

  static const _apiPeriods = ['daily', 'weekly', 'monthly', 'monthly'];
  static const _labels = ['Today', 'Week', 'Month', 'Year'];

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 4, vsync: this);
    _tabController.addListener(() {
      if (!_tabController.indexIsChanging) {
        _periodIndex = _tabController.index;
        _load();
      }
    });
    _load();
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final profile = ref.read(userProfileProvider);
    if (profile == null) return;
    setState(() => _loading = true);
    final data = await AiService.getHoroscope(
      profile: profile,
      period: _apiPeriods[_periodIndex],
    );
    if (!mounted) return;
    setState(() {
      _data = data;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final overall = (_data?['overall'] ?? '').toString();
    final love = _ratingFor(_data?['love']);
    final work = _ratingFor(_data?['career']);
    final money = ((_data?['rating'] as num?)?.toInt() ?? 4).clamp(1, 5);
    final luckyNum = (_data?['luckyNumber'] ?? '7').toString();
    final luckyColor = (_data?['luckyColor'] ?? 'Green').toString();
    final luckyDay = (_data?['luckyDay'] ?? 'East').toString();

    return Scaffold(
      body: MokshaBackground(
        highlightTop: 240,
        child: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(24, 0, 24, 0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _header(context),
                      const SizedBox(height: 6),
                      _tabs(),
                      if (_loading)
                        const Expanded(
                          child: Center(
                            child: CircularProgressIndicator(color: AppColors.gold),
                          ),
                        )
                      else
                        Expanded(
                          child: SingleChildScrollView(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const SizedBox(height: 22),
                                _hero(),
                                const SizedBox(height: 20),
                                Text(
                                  _headlineFor(overall),
                                  textAlign: TextAlign.center,
                                  style: AppTypography.serif(const TextStyle(
                                    fontSize: 27,
                                    height: 1.18,
                                    letterSpacing: -0.3,
                                    color: AppColors.textPrimary,
                                  )),
                                ).animate().fadeIn(duration: 500.ms),
                                const SizedBox(height: 12),
                                Text(
                                  _bodyFor(overall),
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                    fontSize: 15,
                                    color: AppColors.textSecondary,
                                    height: 1.5,
                                  ),
                                ).animate().fadeIn(duration: 500.ms, delay: 100.ms),
                                const SizedBox(height: 18),
                                Container(
                                  padding: const EdgeInsets.only(top: 14),
                                  decoration: const BoxDecoration(
                                    border: Border(
                                      top: BorderSide(color: AppColors.divider, width: 1),
                                    ),
                                  ),
                                  child: Column(
                                    children: [
                                      Row(
                                        children: [
                                          Expanded(child: _dial('Love', love)),
                                          Expanded(child: _dial('Work', work)),
                                          Expanded(child: _dial('Money', money)),
                                        ],
                                      ),
                                      const SizedBox(height: 14),
                                      Row(
                                        children: [
                                          Expanded(child: _stat('Lucky number', luckyNum)),
                                          Expanded(child: _stat('Direction', luckyDay)),
                                          Expanded(child: _stat('Colour', luckyColor)),
                                        ],
                                      ),
                                    ],
                                  ),
                                ).animate().fadeIn(duration: 500.ms, delay: 200.ms),
                                _nakshatraCard()
                                    .animate()
                                    .fadeIn(duration: 500.ms, delay: 300.ms),
                                const SizedBox(height: 24),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              MokshaBottomNav(
                current: MokshaTab.today,
                onSelect: _onNav,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _header(BuildContext context) {
    final label = _dateLabel();
    return SizedBox(
      height: 44,
      child: Row(
        children: [
          IconButton(
            iconSize: 22,
            icon: const Icon(Icons.chevron_left, color: AppColors.goldLight),
            // If Horoscope was pushed on top of Home, pop back to it;
            // if it replaced Home (tab-switched here), push a fresh
            // Home so the back arrow always gets the user there.
            onPressed: () {
              final nav = Navigator.of(context);
              if (nav.canPop()) {
                nav.pop();
              } else {
                nav.pushReplacement(
                  MaterialPageRoute(builder: (_) => const HomeScreen()),
                );
              }
            },
          ),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Text(
                  'Your horoscope',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textPrimary,
                  ),
                ),
                Text(
                  label,
                  style: const TextStyle(fontSize: 13, color: AppColors.textSecondary),
                ),
              ],
            ),
          ),
          const SizedBox(width: 24),
        ],
      ),
    );
  }

  Widget _tabs() {
    return Container(
      decoration: const BoxDecoration(
        border: Border(
          bottom: BorderSide(color: AppColors.divider, width: 1),
        ),
      ),
      child: Row(
        children: List.generate(4, (i) {
          final active = _periodIndex == i;
          return Expanded(
            child: InkWell(
              onTap: () {
                setState(() => _periodIndex = i);
                _tabController.animateTo(i);
                _load();
              },
              child: Container(
                height: 44,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(
                      color: active ? AppColors.gold : Colors.transparent,
                      width: 2,
                    ),
                  ),
                ),
                child: Text(
                  _labels[i],
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: active ? FontWeight.w600 : FontWeight.w400,
                    color: active ? AppColors.goldLight : AppColors.textSecondary,
                  ),
                ),
              ),
            ),
          );
        }),
      ),
    );
  }

  Widget _hero() {
    return Center(
      child: Container(
        width: 200,
        height: 120,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(60),
          gradient: const RadialGradient(
            colors: [
              Color(0x66F0D3A4),
              Color(0x11F0D3A4),
              Color(0x00F0D3A4),
            ],
          ),
        ),
        alignment: Alignment.center,
        child: const SafeArtifactImage(
          ArtifactImages.moonWaxing84,
          width: 92,
          height: 92,
          semanticLabel: 'Waxing moon',
        ),
      ),
    );
  }

  Widget _nakshatraCard() {
    return Container(
      margin: const EdgeInsets.only(top: 18),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.divider, width: 1),
      ),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: const SafeArtifactImage(
              ArtifactImages.nakshatraRohiniChariot,
              width: 72,
              height: 72,
              fit: BoxFit.cover,
              semanticLabel: 'Nakshatra symbol',
            ),
          ),
          const SizedBox(width: 14),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Tonight’s nakshatra',
                  style: TextStyle(
                    fontSize: 12,
                    color: AppColors.gold,
                    fontWeight: FontWeight.w500,
                    letterSpacing: 0.3,
                  ),
                ),
                SizedBox(height: 2),
                Text(
                  'Carry what matters, leave the rest',
                  style: TextStyle(
                    fontSize: 14,
                    height: 1.4,
                    color: AppColors.textPrimary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _dial(String label, int filled) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label,
            style: const TextStyle(fontSize: 13, color: AppColors.textSecondary)),
        const SizedBox(height: 6),
        Row(
          children: List.generate(5, (i) {
            final on = i < filled;
            return Container(
              margin: const EdgeInsets.only(right: 5),
              width: 9,
              height: 9,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: on ? AppColors.gold : Colors.transparent,
                border: Border.all(color: AppColors.gold, width: 1),
              ),
            );
          }),
        ),
      ],
    );
  }

  Widget _stat(String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label,
            style: const TextStyle(fontSize: 13, color: AppColors.textSecondary)),
        const SizedBox(height: 2),
        Text(value,
            style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary)),
      ],
    );
  }

  String _dateLabel() {
    final now = DateTime.now();
    switch (_periodIndex) {
      case 0:
        return DateFormat('EEEE, d MMMM yyyy').format(now);
      case 1:
        return 'This week';
      case 2:
        return DateFormat('MMMM yyyy').format(now);
      case 3:
        return DateFormat('yyyy').format(now);
    }
    return '';
  }

  // Server gives one long paragraph; split so the artifact's
  // headline + body layout has something to render. First sentence
  // becomes the big serif headline, the rest the muted body.
  String _headlineFor(String overall) {
    if (overall.trim().isEmpty) return 'The sky is quiet. Breathe.';
    final i = overall.indexOf(RegExp(r'[.!?]\s'));
    if (i < 0 || i > 140) return overall.length > 140 ? overall.substring(0, 140) + '…' : overall;
    return overall.substring(0, i + 1).trim();
  }

  String _bodyFor(String overall) {
    if (overall.trim().isEmpty) return '';
    final i = overall.indexOf(RegExp(r'[.!?]\s'));
    if (i < 0 || i > 140) return '';
    return overall.substring(i + 2).trim();
  }

  // Each AI-generated "love"/"career" text — we don't need the prose
  // on the dial card, just a 0-5 rating. The field is prose, so
  // approximate: positive-tone keywords lift to 5, negative-tone
  // sink to 2. Neutral stays at 4 (the artifact's typical setting).
  int _ratingFor(dynamic field) {
    final s = (field ?? '').toString().toLowerCase();
    if (s.isEmpty) return 4;
    final pos = ['great', 'excellent', 'wonderful', 'favorable', 'strong', 'bloom', 'auspicious'];
    final neg = ['avoid', 'difficult', 'challenging', 'strain', 'caution', 'conflict', 'tense'];
    final hit = (List<String> ws) => ws.any((w) => s.contains(w));
    if (hit(pos) && !hit(neg)) return 5;
    if (hit(neg) && !hit(pos)) return 2;
    return 4;
  }

  void _onNav(MokshaTab tab) {
    Widget? next;
    switch (tab) {
      case MokshaTab.today:
        return;
      case MokshaTab.home:
        // If Home is right under us on the stack, just pop back to
        // it. Only push a fresh Home as a last resort.
        final nav = Navigator.of(context);
        if (nav.canPop()) {
          nav.pop();
          return;
        }
        next = const HomeScreen();
        break;
      case MokshaTab.kundli:
        next = const KundliScreen();
        break;
      case MokshaTab.palm:
        next = const PalmUploadScreen();
        break;
      case MokshaTab.match:
        next = const MatchScreen();
        break;
    }
    Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => next!));
  }
}
