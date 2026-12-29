import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../providers/providers.dart';
import '../services/home_daily_service.dart';
import '../theme/app_theme.dart';
import '../utils/artifact_images.dart';
import '../widgets/moksha_bottom_nav.dart';
import 'first_insight_screen.dart';
import 'kundli_screen.dart';
import 'horoscope_screen.dart';
import 'palm_upload_screen.dart';
import 'chat_screen.dart';
import 'settings_screen.dart';
import 'mulank_screen.dart';
import 'match_screen.dart';

/// Moksha v2 Home — matches the RealHomeTaurus artboard.
///
/// Layout, top to bottom:
///   * Top bar: menu button, name + rashi/nakshatra, profile chip
///   * Tonight header + serif headline ("The Moon is in <nak>, your
///     birth star")
///   * Ask Moksha card — big serif title, radial red-gold glow,
///     input-shaped CTA to the chat screen
///   * Three editorial lines, each with a Devanagari numeral marker
///   * "Yesterday we said" card (only when there is one)
///   * Mulank card
///   * Moksha bottom nav
///
/// Everything above the nav scrolls together so a shorter phone
/// still reveals Mulank; nothing is pinned to the bottom except the
/// nav itself.
class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  HomeDaily? _today;
  // readPreviousFromLocal returns the raw map {date, headline, lines,
  // gap}, not a full HomeDaily, so keep it in its map shape.
  Map<String, dynamic>? _yesterday;
  bool _loading = false;
  // null = never attempted; true = last fetch succeeded or is in
  // flight; false = last fetch returned no payload (server cold-
  // start, auth lost, missing birth time, etc). Drives the empty-
  // state copy below the Ask Moksha card.
  bool? _lastFetchOk;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadDaily();
      _maybeShowFirstInsight();
    });
  }

  Future<void> _loadDaily() async {
    final profile = ref.read(userProfileProvider);
    if (profile == null || _loading) return;
    setState(() => _loading = true);
    try {
      final data = await HomeDailyService.fetchToday(profile: profile);
      if (!mounted) return;
      // Try local SharedPreferences first (zero-cost, no network).
      // Fall back to the Firestore copy for users on a fresh install
      // or a new device — the server writes users/{uid}/daily/{date}
      // every time it generates a reading, so yesterday's payload is
      // reachable even when local storage is empty. Without this
      // fallback the "Yesterday we said" card never appears after a
      // reinstall, since the user has no prior day in local prefs.
      var prev = await HomeDailyService.readPreviousFromLocal();
      prev ??= await HomeDailyService.readPreviousFromFirestore();
      if (!mounted) return;
      setState(() {
        _today = data;
        _yesterday = prev;
        _lastFetchOk = data != null;
      });
    } catch (_) {
      if (mounted) setState(() => _lastFetchOk = false);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _maybeShowFirstInsight() async {
    final profile = ref.read(userProfileProvider);
    if (profile == null) return;
    if (await FirstInsightScreen.hasBeenShown()) return;
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => const FirstInsightScreen()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(userProfileProvider);
    final name = profile?.name ?? 'friend';
    final greeting = _greetingFor(DateTime.now());
    final subtitle = _buildSubtitle();
    final headline = _today?.headline.isNotEmpty == true
        ? _today!.headline
        : 'The sky is quiet. Breathe.';
    final tonightLabel =
        'Tonight, ${DateFormat('d MMMM').format(DateTime.now())}';

    return Scaffold(
      body: MokshaBackground(
        highlightTop: 170,
        child: Stack(
          children: [
            // Subtle moon backdrop — top-right corner, low opacity,
            // with a maroon scrim on top so the serif headline and
            // Ask Moksha card still read cleanly. Previously filled
            // the whole upper half at 0.42 which drowned the text.
            Positioned(
              top: -40,
              right: -60,
              child: IgnorePointer(
                child: Opacity(
                  opacity: 0.18,
                  child: SafeArtifactImage(
                    ArtifactImages.homeBackground,
                    height: 320,
                    width: 320,
                    fit: BoxFit.cover,
                    semanticLabel: '',
                  ),
                ),
              ),
            ),
            // Scrim fading the moon out below the headline area so
            // nothing visually competes with the Ask Moksha card.
            const Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Color(0x00180C16),
                        Color(0x66180C16),
                        Color(0xFF180C16),
                      ],
                      stops: [0.0, 0.35, 0.55],
                    ),
                  ),
                ),
              ),
            ),
            SafeArea(
              child: Column(
            children: [
              Expanded(
                child: RefreshIndicator(
                  color: AppColors.gold,
                  backgroundColor: AppColors.surface,
                  onRefresh: _loadDaily,
                  child: SingleChildScrollView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _TopBar(
                          greeting: '$greeting, $name',
                          subtitle: subtitle,
                          initials: _initialsOf(name),
                          onMenu: () => Navigator.of(context).push(
                            MaterialPageRoute(builder: (_) => const SettingsScreen()),
                          ),
                        ).animate().fadeIn(duration: 500.ms),
                        const SizedBox(height: 26),

                        Text(
                          tonightLabel,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w500,
                            color: AppColors.gold,
                          ),
                        ).animate().fadeIn(duration: 500.ms, delay: 100.ms),
                        const SizedBox(height: 4),
                        Text(
                          headline,
                          style: AppTypography.serif(const TextStyle(
                            fontSize: 35,
                            height: 1.12,
                            letterSpacing: -0.5,
                            color: AppColors.textPrimary,
                          )),
                        ).animate().fadeIn(duration: 500.ms, delay: 150.ms),

                        const SizedBox(height: 28),
                        _AskMokshaCard(
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute(builder: (_) => const ChatScreen()),
                          ),
                        ).animate().fadeIn(duration: 500.ms, delay: 250.ms),

                        const SizedBox(height: 24),
                        if (_today != null)
                          _LinesList(lines: _today!.lines)
                              .animate()
                              .fadeIn(duration: 500.ms, delay: 350.ms)
                        else if (_loading)
                          const _ReadingLoading()
                        else if (_lastFetchOk == false)
                          _ReadingError(
                            onRetry: _loadDaily,
                            reason: HomeDailyService.lastErrorReason,
                          ),

                        if (_yesterday != null) ...[
                          const SizedBox(height: 22),
                          _YesterdayCard(
                            lineFromYesterday: _pickYesterdayLine(_yesterday!),
                          ).animate().fadeIn(duration: 500.ms, delay: 450.ms),
                        ],

                        if (profile != null) ...[
                          const SizedBox(height: 14),
                          // Server's `mulankToday` is a SHORT LABEL
                          // string like "Supportive day ahead" (the
                          // engine returns it as a 28-char max text,
                          // not a digit). The digit itself is the
                          // user's birth-day mulank — reduce the DOB's
                          // day of month to a 1–9 single digit here.
                          // Previously `mulank` was passed the label
                          // string, so _toDevanagari saw letters and
                          // rendered them vertically at 40pt serif
                          // inside the 44-wide numeral slot.
                          _MulankRow(
                            mulank: _mulankDigitFromDob(profile.dateOfBirth),
                            label: _today?.mulankToday.isNotEmpty == true
                                ? _today!.mulankToday
                                : _mulankLabelFor(
                                    _mulankDigitFromDob(profile.dateOfBirth)),
                            onTap: () => Navigator.of(context).push(
                              MaterialPageRoute(builder: (_) => const MulankScreen()),
                            ),
                          ).animate().fadeIn(duration: 500.ms, delay: 550.ms),
                        ],

                        const SizedBox(height: 24),
                      ],
                    ),
                  ),
                ),
              ),
              MokshaBottomNav(
                current: MokshaTab.home,
                onSelect: _onNav,
              ),
            ],
          ),
        ),
          ],
        ),
      ),
    );
  }

  void _onNav(MokshaTab tab) {
    Widget? next;
    switch (tab) {
      case MokshaTab.home:
        return;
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
        next = const MatchScreen();
        break;
    }
    // Sibling tabs replace Home rather than push on top of it so the
    // back stack doesn't grow with each tab swap.
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => next!),
    );
  }

  String _pickYesterdayLine(Map<String, dynamic> prev) {
    final lines = (prev['lines'] as List? ?? const <dynamic>[])
        .map((e) => e.toString())
        .toList();
    if (lines.isEmpty) return (prev['headline'] ?? '').toString();
    return lines.first;
  }

  String _buildSubtitle() {
    final data = _today;
    if (data == null) return 'Welcome home';
    final rashi = data.moonSignNow;
    final nak = data.moonNakshatraNow;
    if (rashi.isEmpty && nak.isEmpty) return 'Welcome home';
    if (rashi.isEmpty) return nak;
    if (nak.isEmpty) return '$rashi Rashi';
    return '$rashi Rashi, $nak';
  }

  String _initialsOf(String name) {
    final parts = name.trim().split(RegExp(r'\s+'));
    if (parts.isEmpty) return '?';
    if (parts.length == 1) return parts[0].characters.take(2).join().toUpperCase();
    return (parts[0].characters.first + parts.last.characters.first).toUpperCase();
  }

  String _greetingFor(DateTime d) {
    final h = d.hour;
    if (h < 5) return 'Still up';
    if (h < 12) return 'Good morning';
    if (h < 17) return 'Good afternoon';
    return 'Good evening';
  }

  /// Ank Jyotish birth-number: sum the digits of the DOB's day of
  /// month and reduce to a single digit 1–9. 29 → 2+9=11 → 1+1=2;
  /// 5 → 5. Returns "" when DOB is missing so the card is hidden.
  String _mulankDigitFromDob(DateTime? dob) {
    if (dob == null) return '';
    int n = dob.day;
    while (n > 9) {
      var s = 0;
      while (n > 0) { s += n % 10; n ~/= 10; }
      n = s;
    }
    return n.toString();
  }

  String _mulankLabelFor(String n) {
    switch (n) {
      case '1': return 'A day to lead gently';
      case '2': return 'A day to listen';
      case '3': return 'A day to speak clearly';
      case '4': return 'A day for small, sure steps';
      case '5': return 'A day to meet people';
      case '6': return 'A day for home and love';
      case '7': return 'A day for quiet thinking';
      case '8': return 'A day for hard work';
      case '9': return 'A day to finish something';
    }
    return 'Your number today';
  }
}

// ─── Pieces ────────────────────────────────────────────────────

/// A small concentric-ring mandala drawn with CustomPaint, used as a
/// visual anchor on Home's empty states so the view never reads as
/// broken. Pure vector — no network assets, no asset bundling.
class _Mandala extends StatelessWidget {
  const _Mandala({this.size = 120});
  final double size;
  @override
  Widget build(BuildContext context) => SizedBox(
        width: size,
        height: size,
        child: CustomPaint(painter: _MandalaPainter()),
      );
}

class _MandalaPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    final r = size.width / 2;
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = AppColors.gold;
    final soft = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = AppColors.divider;
    canvas.drawCircle(c, r, line);
    canvas.drawCircle(c, r * 0.72, soft);
    canvas.drawCircle(c, r * 0.44, line);
    canvas.drawCircle(c, r * 0.22, soft);
    // 8-point star spokes.
    for (var i = 0; i < 8; i++) {
      final a = (i * 3.1415926 * 2) / 8;
      final o1 = Offset(c.dx + r * 0.22 * dx(a), c.dy + r * 0.22 * dy(a));
      final o2 = Offset(c.dx + r * dx(a), c.dy + r * dy(a));
      canvas.drawLine(o1, o2, soft);
    }
    // Center gold dot.
    canvas.drawCircle(c, 3, Paint()..color = AppColors.gold);
  }

  double dx(double a) => math.cos(a);
  double dy(double a) => math.sin(a);

  @override
  bool shouldRepaint(covariant CustomPainter _) => false;
}

/// Empty state while the first /home/daily call is in flight — the
/// Render backend cold-starts in ~30-60s after an idle window, so a
/// fresh launch can take a real beat before the three lines appear.
class _ReadingLoading extends StatelessWidget {
  const _ReadingLoading();
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(vertical: 24),
        alignment: Alignment.center,
        child: Column(
          children: const [
            _Mandala(size: 120),
            SizedBox(height: 18),
            SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(
                strokeWidth: 2, color: AppColors.gold),
            ),
            SizedBox(height: 10),
            Text(
              'Reading your chart for today…',
              style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
            ),
          ],
        ),
      );
}

/// Shown when /home/daily returned null — most commonly a Render
/// cold-start timeout or a missing birth time. Pull-to-refresh also
/// re-runs the fetch, but a visible Retry button avoids the user
/// wondering whether the app is just empty.
class _ReadingError extends StatelessWidget {
  const _ReadingError({required this.onRetry, this.reason});
  final VoidCallback onRetry;
  final String? reason;
  @override
  Widget build(BuildContext context) {
    // Prefer the specific reason HomeDailyService captured. Fall
    // back to the generic copy only when nothing specific is known.
    final hasReason = reason != null && reason!.isNotEmpty;
    final body = hasReason
        ? reason!
        : 'The server may be waking up. Try again in a moment.';
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.divider, width: 1),
      ),
      child: Column(
        children: [
          const _Mandala(size: 100),
          const SizedBox(height: 14),
          const Text(
            "Couldn't read your chart",
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            body,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 13, color: AppColors.textSecondary),
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 40,
            child: OutlinedButton(
              onPressed: onRetry,
              style: OutlinedButton.styleFrom(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20),
                ),
                side: const BorderSide(color: AppColors.gold),
                foregroundColor: AppColors.goldLight,
              ),
              child: const Text('Try again'),
            ),
          ),
        ],
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.greeting,
    required this.subtitle,
    required this.initials,
    required this.onMenu,
  });

  final String greeting;
  final String subtitle;
  final String initials;
  final VoidCallback onMenu;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 44,
      child: Row(
        children: [
          IconButton(
            iconSize: 22,
            icon: const Icon(Icons.menu, color: AppColors.goldLight),
            onPressed: onMenu,
          ),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  greeting,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textPrimary,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  subtitle,
                  style: const TextStyle(
                    fontSize: 13,
                    color: AppColors.textSecondary,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: AppColors.surface,
              border: Border.all(color: AppColors.gold, width: 1),
            ),
            alignment: Alignment.center,
            child: Text(
              initials,
              style: const TextStyle(
                color: AppColors.goldLight,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _AskMokshaCard extends StatelessWidget {
  const _AskMokshaCard({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 18, 14, 14),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: AppColors.gold, width: 1),
          gradient: const RadialGradient(
            center: Alignment(0, 1.1),
            radius: 0.9,
            colors: [Color(0x4DD9472B), Color(0x1AD4A574), Color(0x00D4A574)],
            stops: [0, 0.55, 1],
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Ask Moksha anything',
              style: AppTypography.serif(const TextStyle(
                fontSize: 27,
                height: 1.1,
                letterSpacing: -0.3,
                color: AppColors.textPrimary,
              )),
            ),
            const SizedBox(height: 3),
            const Text(
              'Your free question for today is ready',
              style: TextStyle(fontSize: 14, color: AppColors.goldLight),
            ),
            const SizedBox(height: 12),
            Container(
              height: 50,
              padding: const EdgeInsets.fromLTRB(16, 0, 4, 0),
              decoration: BoxDecoration(
                color: AppColors.maroon,
                borderRadius: BorderRadius.circular(25),
                border: Border.all(color: AppColors.divider, width: 1),
              ),
              child: Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Love, work, money, family…',
                      style: TextStyle(color: AppColors.textSecondary, fontSize: 15),
                    ),
                  ),
                  Container(
                    width: 40,
                    height: 40,
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      color: AppColors.gold,
                    ),
                    alignment: Alignment.center,
                    child: const Icon(Icons.arrow_forward, color: AppColors.onGold, size: 20),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LinesList extends StatelessWidget {
  const _LinesList({required this.lines});
  final List<String> lines;

  static const _devNumerals = ['१', '२', '३', '४', '५', '६', '७', '८', '९'];

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        for (var i = 0; i < lines.length; i++)
          Padding(
            padding: EdgeInsets.only(top: i == 0 ? 0 : 11),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 18,
                  child: Text(
                    _devNumerals[i < _devNumerals.length ? i : 0],
                    style: AppTypography.hindi(const TextStyle(
                      fontSize: 15,
                      color: AppColors.gold,
                    )),
                  ),
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    lines[i],
                    style: AppTypography.serif(const TextStyle(
                      fontSize: 20,
                      height: 1.25,
                      color: AppColors.textPrimary,
                    )),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _YesterdayCard extends StatefulWidget {
  const _YesterdayCard({required this.lineFromYesterday});
  final String lineFromYesterday;

  @override
  State<_YesterdayCard> createState() => _YesterdayCardState();
}

class _YesterdayCardState extends State<_YesterdayCard> {
  // null = not answered yet; 0 Yes / 1 Partly / 2 No
  int? _pick;

  @override
  Widget build(BuildContext context) {
    final answered = _pick != null;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Yesterday we said',
            style: TextStyle(fontSize: 13, color: AppColors.gold),
          ),
          const SizedBox(height: 1),
          Text(
            widget.lineFromYesterday,
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              height: 1.45,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 44,
            child: answered
                ? const Text(
                    'Noted. Three new lines tomorrow.',
                    style: TextStyle(fontSize: 14, color: AppColors.goldLight),
                  )
                : Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Did it happen?',
                          style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
                        ),
                      ),
                      _pill('Yes', 0),
                      const SizedBox(width: 6),
                      _pill('Partly', 1),
                      const SizedBox(width: 6),
                      _pill('No', 2),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  Widget _pill(String label, int idx) {
    return OutlinedButton(
      onPressed: () => setState(() => _pick = idx),
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(50, 44),
        padding: const EdgeInsets.symmetric(horizontal: 12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        side: const BorderSide(color: AppColors.divider, width: 1),
        foregroundColor: AppColors.textPrimary,
      ),
      child: Text(label, style: const TextStyle(fontSize: 14)),
    );
  }
}

class _MulankRow extends StatelessWidget {
  const _MulankRow({required this.mulank, required this.label, required this.onTap});
  final String mulank;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        constraints: const BoxConstraints(minHeight: 64),
        padding: const EdgeInsets.fromLTRB(16, 8, 10, 8),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.gold, width: 1),
        ),
        child: Row(
          children: [
            SizedBox(
              width: 44,
              child: Text(
                _toDevanagari(mulank),
                textAlign: TextAlign.center,
                style: AppTypography.hindi(const TextStyle(
                  fontSize: 40,
                  height: 1.1,
                  color: AppColors.goldLight,
                )),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Mulank $mulank',
                    style: const TextStyle(
                      fontSize: 15,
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
            Container(
              height: 40,
              padding: const EdgeInsets.fromLTRB(14, 0, 10, 0),
              decoration: BoxDecoration(
                color: AppColors.surfaceLight,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Row(
                children: [
                  const Text(
                    'See why',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: AppColors.goldLight,
                    ),
                  ),
                  const SizedBox(width: 4),
                  const Icon(Icons.chevron_right, color: AppColors.goldLight, size: 18),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  static const _dev = {
    '0': '०', '1': '१', '2': '२', '3': '३', '4': '४',
    '5': '५', '6': '६', '7': '७', '8': '८', '9': '९',
  };

  String _toDevanagari(String n) {
    return n.characters.map((c) => _dev[c] ?? c).join();
  }
}
