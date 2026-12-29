// ignore_for_file: unused_element
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../theme/app_theme.dart';
import '../config/api_config.dart';
import '../providers/providers.dart';
import '../widgets/kundli_chart.dart';
import '../widgets/mahadasha_progress_ring.dart';
import '../widgets/moksha_bottom_nav.dart';
import '../models/user_profile.dart';
import '../services/ai_service.dart';
import '../utils/artifact_images.dart';
import 'user_details_screen.dart';
import '../theme/m_page_route.dart';
import 'home_screen.dart';
import 'horoscope_screen.dart';
import 'palm_upload_screen.dart';
import 'match_screen.dart';

/// Build Firebase-authed headers for the kundli/chart API.
/// Server's `/chart` endpoint now requires a Bearer token (security backport)
/// — without this header it returns 401 and the screen shows "retry".
Future<Map<String, String>> _kundliAuthHeaders() async {
  final user = FirebaseAuth.instance.currentUser;
  String token = '';
  if (user != null) {
    try {
      token = await user.getIdToken() ?? '';
    } catch (_) {}
  }
  return {
    'Content-Type': 'application/json',
    if (token.isNotEmpty) 'Authorization': 'Bearer $token',
  };
}

class KundliScreen extends ConsumerStatefulWidget {
  const KundliScreen({super.key});

  @override
  ConsumerState<KundliScreen> createState() => _KundliScreenState();
}

class _KundliScreenState extends ConsumerState<KundliScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  Map<String, dynamic>? _chartData;
  bool _isLoading = true;
  String? _error;

  // v2 layout state: which chart tab is on, and which graha is
  // selected in the picker row under the chart.
  // 0 = Rashi (D1), 1 = Marriage (D9), 2 = Career (D10).
  int _tabIndex = 0;
  String _selectedGraha = 'Jupiter';

  // Personalized insights — main D1 reading split into 5 sections.
  Map<String, String> _insights = {};
  bool _insightsLoading = false;
  String? _insightsError;

  // Dedicated D9 (Navamsha) and D10 (Career) readings.
  // The previous build reused the main D1 response and parsed it for
  // RELATIONSHIPS / CAREER sections. When the AI used different headings
  // or skipped a section, those tabs were empty. Fetching them
  // independently with chart-specific prompts guarantees content even
  // when the main parse fails, AND gives the AI Navamsha/Dasamsa
  // positions to actually reason about.
  String? _navamshaInsight;
  bool _navamshaLoading = false;
  String? _navamshaError;

  String? _careerInsight;
  bool _careerLoading = false;
  String? _careerError;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    // Lazy-load divisional-chart insights only when the user actually
    // opens those tabs. Prevents burning rate-limit budget on tabs the
    // user never visits — the previous build kicked off all three AI
    // calls in parallel, which on free/trial plans was tripping the
    // server's daily rate limit and causing the screen to fall back
    // to canned template responses (the "pre-written text" complaint).
    _tabController.addListener(_onTabChanged);
    _loadChart();
  }

  @override
  void dispose() {
    _tabController.removeListener(_onTabChanged);
    _tabController.dispose();
    super.dispose();
  }

  void _onTabChanged() {
    if (_tabController.indexIsChanging) return;
    if (_chartData == null) return;
    final idx = _tabController.index;
    if (idx == 1 &&
        _navamshaInsight == null &&
        !_navamshaLoading &&
        _navamshaError == null) {
      _loadNavamshaInsight();
    } else if (idx == 2 &&
        _careerInsight == null &&
        !_careerLoading &&
        _careerError == null) {
      _loadCareerInsight();
    }
  }

  // ─── Insight cache ────────────────────────────────────────────
  // Once a reading lands, persist it per profile so re-opening the
  // Kundli screen doesn't burn a /chat rate-limit slot. Each profile
  // gets at most 3 chat-quota calls ever (D1 + D9 + D10), instead of
  // 3 per chart-view. Cache key derives from birth details so editing
  // the profile invalidates the old reading.
  String _cacheKeyFor(UserProfile p, String section) {
    final dob = p.dateOfBirth;
    final iso = '${dob.year}-${dob.month}-${dob.day}';
    // Version suffix bumped (v2) when the prompt strategy changes — old
    // cached readings (which were template fallbacks from when the
    // prompt exceeded MAX_QUESTION_LEN=500) won't be served. Bump again
    // any time the prompt structure changes meaningfully.
    return 'kundli_insight_v4::${p.name}::$iso::${p.timeOfBirth ?? ""}'
        '::${p.placeOfBirth}::$section';
  }

  Future<String?> _readCachedInsight(UserProfile p, String section) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_cacheKeyFor(p, section));
      if (raw == null || raw.isEmpty) return null;
      return raw;
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeCachedInsight(
      UserProfile p, String section, String text) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_cacheKeyFor(p, section), text);
    } catch (_) {}
  }

  Future<void> _loadChart() async {
    final profile = ref.read(userProfileProvider);
    if (profile == null) return;

    setState(() {
      _isLoading = true;
      _error = null;
    });

    try {
      final url = Uri.parse('${ApiConfig.cloudFunctionBaseUrl}/chart');
      // Server expects YYYY-MM-DD; profile.dobFormatted is DD/MM/YYYY,
      // so format here directly from the DateTime to avoid the mismatch.
      final dob = profile.dateOfBirth;
      final dobIso =
          '${dob.year.toString().padLeft(4, '0')}-${dob.month.toString().padLeft(2, '0')}-${dob.day.toString().padLeft(2, '0')}';
      final headers = await _kundliAuthHeaders();
      final response = await http.post(
        url,
        headers: headers,
        body: jsonEncode({
          'birthDate': dobIso,
          'birthTime': profile.timeOfBirth ?? '',
          'place': profile.placeOfBirth,
          // Exact birthplace coordinates when the profile has them. This
          // screen draws the houses and the vargas, so the birthplace
          // timezone — which the server derives from lat/lon — decides
          // the ascendant. A geocode that lands on the wrong town of the
          // same name rotates every house in the chart.
          ...AiService.coordsOf(profile),
        }),
      ).timeout(const Duration(seconds: 60));

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        if (mounted) {
          setState(() {
            _chartData = data;
            _isLoading = false;
          });
          // Only kick off the D1 main reading on chart load. D9 and D10
          // readings are lazy-loaded via _onTabChanged when the user
          // actually opens those tabs.
          _loadInsights();
        }
      } else {
        // Surface the actual server response so issues like rate-limit
        // (429), auth (401), bad-input (400) and server errors (5xx)
        // are diagnosable without USB-attached debug. The previous
        // "Could not calculate chart" message hid all of these.
        String detail = '${response.statusCode}';
        try {
          final body = jsonDecode(response.body) as Map<String, dynamic>;
          final err = body['error']?.toString();
          if (err != null && err.isNotEmpty) detail = '$detail: $err';
        } catch (_) {
          // Body wasn't JSON — include first chunk of raw body.
          final raw = response.body;
          if (raw.isNotEmpty) {
            detail = '$detail: ${raw.length > 120 ? raw.substring(0, 120) : raw}';
          }
        }
        print('[CHART] Non-200 from /chart — $detail');
        if (mounted) {
          setState(() {
            _error = 'Could not calculate chart ($detail)';
            _isLoading = false;
          });
        }
      }
    } catch (e) {
      print('[CHART] Network/timeout: $e');
      if (mounted) {
        setState(() {
          _error = 'Connection error: $e';
          _isLoading = false;
        });
      }
    }
  }

  // Build house planets map for D1 chart from server data
  Map<int, List<ChartPlanet>> _buildD1Planets() {
    if (_chartData == null) return {};
    final planets = _chartData!['planets'] as Map<String, dynamic>? ?? {};
    final Map<int, List<ChartPlanet>> result = {};

    for (final entry in planets.entries) {
      final name = entry.key;
      final data = entry.value as Map<String, dynamic>;
      // Go via num so an upstream change that returns a double (e.g.
      // 1.0 instead of 1) doesn't crash the kundli screen — `as int?`
      // throws on doubles.
      final house = (data['house'] as num?)?.toInt() ?? 0;
      if (house < 1 || house > 12) continue;

      final abbr = KundliChart.planetAbbr[name] ?? name.substring(0, 2);
      final isRetro = data['isRetrograde'] == true;

      result.putIfAbsent(house, () => []);
      result[house]!.add(ChartPlanet(abbr, isRetrograde: isRetro));
    }
    return result;
  }

  // Build house planets map for divisional charts (D9, D10, D20)
  Map<int, List<ChartPlanet>> _buildDivisionalPlanets(String key) {
    if (_chartData == null) return {};
    final divData = _chartData![key] as Map<String, dynamic>? ?? {};
    if (divData.isEmpty) return {};

    // Get ascendant sign for this divisional chart
    final ascSign = divData['Ascendant']?.toString() ?? '';
    if (ascSign.isEmpty) return {};

    final ascIndex = KundliChart.signToIndex(ascSign);
    final Map<int, List<ChartPlanet>> result = {};

    for (final entry in divData.entries) {
      if (entry.key == 'Ascendant') continue;
      final planetName = entry.key;
      final signName = entry.value?.toString() ?? '';
      if (signName.isEmpty) continue;

      final planetSignIndex = KundliChart.signToIndex(signName);
      final house = ((planetSignIndex - ascIndex + 12) % 12) + 1;

      final abbr = KundliChart.planetAbbr[planetName] ?? planetName.substring(0, 2);
      result.putIfAbsent(house, () => []);
      result[house]!.add(ChartPlanet(abbr));
    }
    return result;
  }

  int _getDivisionalAscendant(String key) {
    if (_chartData == null) return 0;
    final divData = _chartData![key] as Map<String, dynamic>? ?? {};
    final ascSign = divData['Ascendant']?.toString() ?? '';
    if (ascSign.isEmpty) return 0;
    return KundliChart.signToIndex(ascSign);
  }

  /// Helper: format a single planet's D1 position concisely.
  /// Returns empty string if the planet isn't in the chart data.
  String _planetLine(String planetName) {
    final planets = _chartData?['planets'] as Map<String, dynamic>?;
    final m = planets?[planetName] as Map<String, dynamic>?;
    if (m == null) return '';
    final retro = m['isRetrograde'] == true ? ' (R)' : '';
    return '$planetName in ${m['sign']} (House ${m['house']}, '
        '${m['nakshatra'] ?? '-'} nakshatra)$retro';
  }

  /// Helper: D9 sign for a planet, or empty if unavailable.
  String _d9Line(String planetName) {
    final d9 = _chartData?['d9Navamsha'] as Map<String, dynamic>?;
    final sign = d9?[planetName]?.toString() ?? '';
    return sign.isEmpty ? '' : '$planetName in $sign';
  }

  /// Helper: D10 sign for a planet.
  String _d10Line(String planetName) {
    final d10 = _chartData?['d10Dasamsa'] as Map<String, dynamic>?;
    final sign = d10?[planetName]?.toString() ?? '';
    return sign.isEmpty ? '' : '$planetName in $sign';
  }

  /// Compact, AI-friendly summary of this user's actual computed chart.
  /// Without this in the prompt, the AI was producing generic readings
  /// from birthdate alone — the user called it "pre-written data."
  String _buildChartContext() {
    final sb = StringBuffer();
    final asc = _chartData?['ascendant'] as Map<String, dynamic>?;
    if (asc != null) {
      final degree = asc['degree']?.toString() ?? '';
      sb.writeln('Ascendant (Lagna): ${asc['sign']}'
          '${degree.isNotEmpty ? ' at $degree°' : ''}'
          ', Nakshatra: ${asc['nakshatra'] ?? '-'}'
          ', Lord: ${asc['lord'] ?? '-'}.');
    }
    final birthNak = _chartData?['birthNakshatra']?.toString();
    if (birthNak != null && birthNak.isNotEmpty) {
      sb.writeln('Birth Nakshatra (Moon): $birthNak.');
    }

    final planets = _chartData?['planets'] as Map<String, dynamic>?;
    if (planets != null && planets.isNotEmpty) {
      sb.writeln('\nD1 Rashi (Birth Chart) Planet Positions:');
      planets.forEach((name, raw) {
        final m = raw as Map<String, dynamic>;
        final retro = m['isRetrograde'] == true ? ' (Retrograde)' : '';
        sb.writeln('  $name: ${m['sign']}, House ${m['house']}, '
            'Nakshatra ${m['nakshatra'] ?? '-'}$retro.');
      });
    }

    final dasha = _chartData?['dasha'] as Map<String, dynamic>?;
    if (dasha != null && dasha.isNotEmpty) {
      sb.writeln('\nCurrent Vimshottari Dasha:');
      sb.writeln('  Mahadasha: ${dasha['mahadasha']}'
          ' (until ${dasha['mahadashaEnd'] ?? '-'}).');
      sb.writeln('  Antardasha: ${dasha['antardasha']}'
          ' (until ${dasha['antardashaEnd'] ?? '-'}).');
      final pratyantar = dasha['pratyantar']?.toString();
      if (pratyantar != null && pratyantar.isNotEmpty) {
        sb.writeln('  Pratyantar: $pratyantar.');
      }
    }

    final d9 = _chartData?['d9Navamsha'] as Map<String, dynamic>?;
    if (d9 != null && d9.isNotEmpty) {
      sb.writeln('\nD9 Navamsha (Marriage / Dharma) Positions:');
      d9.forEach((planet, sign) => sb.writeln('  $planet: $sign.'));
    }

    final d10 = _chartData?['d10Dasamsa'] as Map<String, dynamic>?;
    if (d10 != null && d10.isNotEmpty) {
      sb.writeln('\nD10 Dasamsa (Career) Positions:');
      d10.forEach((planet, sign) => sb.writeln('  $planet: $sign.'));
    }

    return sb.toString();
  }

  Future<void> _loadInsights({bool forceRefresh = false}) async {
    final profile = ref.read(userProfileProvider);
    if (profile == null || _chartData == null) return;

    // Cache hit? Use it. Saves a /chat rate-limit slot.
    if (!forceRefresh) {
      final cached = await _readCachedInsight(profile, 'main');
      if (cached != null && cached.isNotEmpty && mounted) {
        setState(() {
          _insights = _parseInsights(cached);
          _insightsLoading = false;
          _insightsError = null;
        });
        return;
      }
    }

    setState(() {
      _insightsLoading = true;
      _insightsError = null;
    });

    // SHORT topical prompt — under the server's MAX_QUESTION_LEN=500
    // hard cap. Critical lesson: the rag-server's /chat endpoint already
    // computes the chart from the birthDate/birthTime/place fields the
    // app sends, augments the embedding with planet/lagna/dasha context,
    // and includes the chart in the Gemini prompt. Stuffing chart
    // positions into `question` ourselves was redundant AND pushed past
    // the 500-char limit, returning 400 from the server, falling back to
    // the hardcoded keyword templates in AiService — exactly the
    // "pre-written texts" complaint.
    //
    // "Hinglish" alone made Gemini default to Hindi in Devanagari script
    // ("आप मेष लग्न के हैं..."). We explicitly demand ROMAN script — Hindi
    // words spelled phonetically in English letters, mixed with English.
    const insightPrompt =
        'From my birth chart, give me a personalized Vedic reading '
        'covering personality, career, marriage and relationships, '
        'strengths, and challenges. Format with PERSONALITY:, CAREER:, '
        'RELATIONSHIPS:, STRENGTHS:, CHALLENGES: labels — 2-3 lines '
        'each section. Reply in HINGLISH using ROMAN ENGLISH SCRIPT '
        'ONLY (e.g. "Aap Mesh lagna ke hain"). DO NOT use Devanagari '
        'script. Reference my actual lagna, planets and current dasha.';

    try {
      final response = await AiService.getAstrologyResponse(
        profile: profile,
        userMessage: insightPrompt,
        chatHistory: const [],
      );

      if (!mounted) return;

      final answer = response.text.trim();
      // Note: an earlier version of this check rejected responses with
      // empty `sources` as "template fallbacks." That was wrong — the
      // hardcoded templates in AiService are CLIENT-SIDE and only fire
      // when the server call returns null. A 200 with empty sources is
      // a real Gemini reading, just without matched Vedic verses. So
      // we only reject genuinely empty answers here.
      if (answer.isEmpty) {
        setState(() {
          _insightsLoading = false;
          _insightsError =
              'Could not generate your reading right now. Please try again.';
        });
        return;
      }

      final parsed = _parseInsights(answer);
      setState(() {
        _insights = parsed;
        _insightsLoading = false;
        // Even if parsing didn't split into 5 sections, _parseInsights falls
        // back to dumping everything into PERSONALITY — so a non-empty answer
        // always produces at least one card.
        _insightsError = parsed.isEmpty
            ? 'Reading was empty. Tap retry to try again.'
            : null;
      });
      if (parsed.isNotEmpty) {
        _writeCachedInsight(profile, 'main', answer);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _insightsLoading = false;
        _insightsError = 'Connection issue. Tap retry to load your reading.';
      });
    }
  }

  /// Dedicated D9 Navamsha reading. The previous build pulled this out
  /// of the main response by parsing the "RELATIONSHIPS:" section — when
  /// the AI used different wording or skipped that section, the D9 tab
  /// was silent. A focused prompt with the actual D9 positions
  /// guarantees content and is far more chart-specific.
  Future<void> _loadNavamshaInsight({bool forceRefresh = false}) async {
    final profile = ref.read(userProfileProvider);
    if (profile == null || _chartData == null) return;

    if (!forceRefresh) {
      final cached = await _readCachedInsight(profile, 'navamsha');
      if (cached != null && cached.isNotEmpty && mounted) {
        setState(() {
          _navamshaInsight = cached;
          _navamshaLoading = false;
          _navamshaError = null;
        });
        return;
      }
    }

    setState(() {
      _navamshaLoading = true;
      _navamshaError = null;
    });

    // SHORT topical prompt — server already augments with chart data
    // from the birthDate/birthTime/place we pass in. See _loadInsights
    // for full rationale on why client-side chart-context-stuffing was
    // breaking RAG (MAX_QUESTION_LEN=500 on the server).
    const prompt =
        'Give me a Navamsha (D9) reading focused on marriage, '
        'partnership, 7th house, Venus, Jupiter, and dharma / soul '
        'purpose. Reference my actual D9 placements. 4-5 lines. '
        'Reply in HINGLISH using ROMAN ENGLISH SCRIPT ONLY (e.g. '
        '"Aap Mesh lagna ke hain"). DO NOT use Devanagari script.';

    try {
      final response = await AiService.getAstrologyResponse(
        profile: profile,
        userMessage: prompt,
        chatHistory: const [],
      );
      if (!mounted) return;
      final answer = response.text.trim();
      setState(() {
        _navamshaLoading = false;
        if (answer.isEmpty) {
          _navamshaError = 'Could not generate Navamsha reading. Tap retry.';
        } else {
          _navamshaInsight = answer;
        }
      });
      if (answer.isNotEmpty) {
        _writeCachedInsight(profile, 'navamsha', answer);
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _navamshaLoading = false;
        _navamshaError = 'Connection issue. Tap retry to load Navamsha.';
      });
    }
  }

  /// Dedicated D10 Dasamsa (career) reading — see _loadNavamshaInsight
  /// for why this is a separate fetch instead of parsing the main one.
  Future<void> _loadCareerInsight({bool forceRefresh = false}) async {
    final profile = ref.read(userProfileProvider);
    if (profile == null || _chartData == null) return;

    if (!forceRefresh) {
      final cached = await _readCachedInsight(profile, 'career');
      if (cached != null && cached.isNotEmpty && mounted) {
        setState(() {
          _careerInsight = cached;
          _careerLoading = false;
          _careerError = null;
        });
        return;
      }
    }

    setState(() {
      _careerLoading = true;
      _careerError = null;
    });

    // SHORT topical prompt — server augments with chart automatically.
    const prompt =
        'Give me a Dasamsa (D10) career reading focused on profession, '
        'work, 10th house, Sun, Saturn. Cover natural career direction, '
        'professional strengths, areas of achievement, and what to watch '
        'out for at work. Reference my actual D10 placements. 4-5 lines. '
        'Reply in HINGLISH using ROMAN ENGLISH SCRIPT ONLY (e.g. '
        '"Aap Mesh lagna ke hain"). DO NOT use Devanagari script.';

    try {
      final response = await AiService.getAstrologyResponse(
        profile: profile,
        userMessage: prompt,
        chatHistory: const [],
      );
      if (!mounted) return;
      final answer = response.text.trim();
      setState(() {
        _careerLoading = false;
        if (answer.isEmpty) {
          _careerError = 'Could not generate career reading. Tap retry.';
        } else {
          _careerInsight = answer;
        }
      });
      if (answer.isNotEmpty) {
        _writeCachedInsight(profile, 'career', answer);
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _careerLoading = false;
        _careerError = 'Connection issue. Tap retry to load career reading.';
      });
    }
  }

  Map<String, String> _parseInsights(String text) {
    final Map<String, String> result = {};
    final sections = const [
      'PERSONALITY', 'CAREER', 'RELATIONSHIPS', 'STRENGTHS', 'CHALLENGES'
    ];

    // Match a section header strictly: optional markdown bold around the
    // UPPERCASE label, REQUIRED colon. Case-sensitive so the lowercase
    // mentions Gemini sprinkles into intro prose ("personality, career,
    // marriage and...") don't match — that was the bug producing "Career:
    // marriage and" cards.
    RegExp headerFor(String key) =>
        RegExp(r'\*{0,2}' + key + r'\*{0,2}\s*:\s*\*{0,2}');
    // Strip markdown bold tokens that the AI sometimes leaves at the
    // end of a section (e.g. closing **) so the cards render cleanly.
    String clean(String s) =>
        s.replaceAll(RegExp(r'^\s*\*+\s*'), '')
         .replaceAll(RegExp(r'\s*\*+\s*$'), '')
         .trim();

    for (int i = 0; i < sections.length; i++) {
      final key = sections[i];
      final match = headerFor(key).firstMatch(text);
      if (match == null) continue;

      final startPos = match.end;
      int endPos = text.length;
      // Find the *next* section header that appears AFTER this one,
      // searching by absolute position so we don't get fooled by
      // lowercase prose mentions earlier in the response.
      for (int j = 0; j < sections.length; j++) {
        if (j == i) continue;
        final next = headerFor(sections[j]).firstMatch(text);
        if (next != null && next.start > match.end && next.start < endPos) {
          endPos = next.start;
        }
      }
      result[key] = clean(text.substring(startPos, endPos));
    }

    // Parser failed to find any explicit section header — dump the
    // whole reading into Personality so the user still sees something.
    if (result.isEmpty && text.isNotEmpty) {
      result['PERSONALITY'] = clean(text);
    }

    return result;
  }

  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(userProfileProvider);
    if (profile == null) return _buildNoProfileScreen(context);

    return Scaffold(
      body: MokshaBackground(
        highlightTop: 230,
        child: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: _isLoading
                    ? _buildLoadingState()
                    : _error != null
                        ? _buildErrorState()
                        : _buildKundliBody(profile),
              ),
              MokshaBottomNav(
                current: MokshaTab.kundli,
                onSelect: _onKundliNav,
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ─── v2 layout helpers ────────────────────────────────────────

  void _onKundliNav(MokshaTab tab) {
    if (tab == MokshaTab.kundli) return;
    final nav = Navigator.of(context);
    Widget? next;
    switch (tab) {
      case MokshaTab.kundli:
        return;
      case MokshaTab.home:
        if (nav.canPop()) {
          nav.pop();
          return;
        }
        next = const HomeScreen();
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
    nav.pushReplacement(MaterialPageRoute(builder: (_) => next!));
  }

  Widget _buildKundliBody(UserProfile profile) {
    final ascSign =
        (_chartData?['ascendant'] as Map<String, dynamic>?)?['sign']
                ?.toString() ??
            'Aries';
    final ascIndex = KundliChart.signToIndex(ascSign);

    Map<int, List<ChartPlanet>> planets;
    int asc = ascIndex;
    switch (_tabIndex) {
      case 1:
        asc = _getDivisionalAscendant('d9Navamsha');
        planets = _buildDivisionalPlanets('d9Navamsha');
        break;
      case 2:
        asc = _getDivisionalAscendant('d10Dasamsa');
        planets = _buildDivisionalPlanets('d10Dasamsa');
        break;
      default:
        planets = _buildD1Planets();
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildKundliHeader(context, profile),
          const SizedBox(height: 4),
          _buildChartTabs(),
          const SizedBox(height: 14),
          _buildLeadLine(planets),
          const SizedBox(height: 10),
          Center(
            child: SizedBox(
              width: 300,
              height: 300,
              child: CustomPaint(
                painter: _KundliChartPainter(
                  ascendantRashiIndex: asc,
                  housePlanets: planets,
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          _buildGrahaPicker(),
          const SizedBox(height: 6),
          _buildGrahaDetail(),
        ],
      ),
    );
  }

  Widget _buildKundliHeader(BuildContext context, UserProfile profile) {
    // Birth-time formatting mirrors the artifact: "25 March 1996,
    // 4:17 am, Varanasi". Falls back gracefully when a field is
    // missing — we only ever skip empty bits, never render "null".
    final dob = profile.dateOfBirth;
    const months = [
      'January', 'February', 'March', 'April', 'May', 'June',
      'July', 'August', 'September', 'October', 'November', 'December'
    ];
    final dobLabel =
        '${dob.day} ${months[dob.month - 1]} ${dob.year}';
    final tob = (profile.timeOfBirth ?? '').trim();
    final place = profile.placeOfBirth.trim();
    final sub = [
      dobLabel,
      if (tob.isNotEmpty) tob,
      if (place.isNotEmpty) place,
    ].join(', ');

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
                Text(
                  "${profile.name}'s kundli",
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textPrimary,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                if (sub.isNotEmpty)
                  Text(
                    sub,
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
          const SizedBox(width: 24),
        ],
      ),
    );
  }

  Widget _buildChartTabs() {
    const labels = ['Rashi', 'Marriage', 'Career'];
    return Container(
      decoration: const BoxDecoration(
        border: Border(
          bottom: BorderSide(color: AppColors.divider, width: 1),
        ),
      ),
      child: Row(
        children: List.generate(3, (i) {
          final active = _tabIndex == i;
          return Expanded(
            child: InkWell(
              onTap: () => setState(() => _tabIndex = i),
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
                  labels[i],
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: active ? FontWeight.w600 : FontWeight.w400,
                    color: active
                        ? AppColors.goldLight
                        : AppColors.textSecondary,
                  ),
                ),
              ),
            ),
          );
        }),
      ),
    );
  }

  Widget _buildLeadLine(Map<int, List<ChartPlanet>> planets) {
    // Short editorial line above the chart, computed from what's
    // actually in it — e.g. "Your strongest area is the 2nd house /
    // five grahas sit there". When a divisional chart has no data
    // yet (happens on older cached /chart responses), we show the
    // plain tab title so the area doesn't go empty.
    if (_chartData == null) return const SizedBox.shrink();
    if (planets.isEmpty) {
      return Column(
        children: const [
          Text(
            'This chart is still loading.',
            style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
            textAlign: TextAlign.center,
          ),
        ],
      );
    }
    final strongestHouse = planets.entries.fold<MapEntry<int, int>>(
      const MapEntry(0, 0),
      (acc, e) => e.value.length > acc.value
          ? MapEntry(e.key, e.value.length)
          : acc,
    );
    final count = strongestHouse.value;
    final house = strongestHouse.key;
    final head = _tabIndex == 1
        ? 'Your marriage chart'
        : _tabIndex == 2
            ? 'Your career chart'
            : 'Your strongest area is the ${_ordinal(house)} house';
    final body = _tabIndex == 1
        ? 'Navamsha, D9 — how love actually lives for you'
        : _tabIndex == 2
            ? 'Dasamsa, D10 — how your work takes shape'
            : '$count of nine grahas sit in your ${_ordinal(house)} house';
    return Column(
      children: [
        Text(
          head,
          textAlign: TextAlign.center,
          style: AppTypography.serif(const TextStyle(
            fontSize: 22,
            height: 1.2,
            letterSpacing: -0.2,
            color: AppColors.textPrimary,
          )),
        ),
        const SizedBox(height: 3),
        Text(
          body,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 13, color: AppColors.textSecondary),
        ),
      ],
    );
  }

  static String _ordinal(int n) {
    if (n % 100 >= 11 && n % 100 <= 13) return '${n}th';
    switch (n % 10) {
      case 1: return '${n}st';
      case 2: return '${n}nd';
      case 3: return '${n}rd';
      default: return '${n}th';
    }
  }

  static const List<String> _grahaNames = [
    'Sun', 'Moon', 'Mars', 'Mercury', 'Jupiter',
    'Venus', 'Saturn', 'Rahu', 'Ketu',
  ];

  static const Map<String, String> _grahaHindi = {
    'Sun': 'सूर्य', 'Moon': 'चन्द्र', 'Mars': 'मंगल',
    'Mercury': 'बुध', 'Jupiter': 'गुरु', 'Venus': 'शुक्र',
    'Saturn': 'शनि', 'Rahu': 'राहु', 'Ketu': 'केतु',
  };

  Widget _buildGrahaPicker() {
    return SizedBox(
      height: 62,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: _grahaNames.map((name) {
          final active = name == _selectedGraha;
          final abbr = KundliChart.planetAbbr[name] ?? name.substring(0, 2);
          return Expanded(
            child: InkWell(
              onTap: () => setState(() => _selectedGraha = name),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: AppColors.surface,
                      border: Border.all(
                        color: active ? AppColors.gold : AppColors.divider,
                        width: 1,
                      ),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      abbr,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: active
                            ? AppColors.goldLight
                            : AppColors.textSecondary,
                      ),
                    ),
                  ),
                  const SizedBox(height: 3),
                  Container(
                    width: 14,
                    height: 2,
                    decoration: BoxDecoration(
                      color: active ? AppColors.red : Colors.transparent,
                      borderRadius: BorderRadius.circular(1),
                    ),
                  ),
                ],
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildGrahaDetail() {
    final planets =
        _chartData?['planets'] as Map<String, dynamic>? ?? const {};
    final p = planets[_selectedGraha] as Map<String, dynamic>?;
    final sign = p?['sign']?.toString() ?? '';
    final houseNum = (p?['house'] as num?)?.toInt() ?? 0;
    final deg = (p?['degree'] as num?)?.toDouble();
    final place = [
      if (sign.isNotEmpty) sign + (deg != null ? ' ${deg.toStringAsFixed(0)}°' : ''),
      if (houseNum > 0) '${_ordinal(houseNum)} house',
    ].join(', ');

    final dasha = _chartData?['dasha'] as Map<String, dynamic>?;
    final currentMaha = dasha?['mahadasha']?.toString();
    final isCurrentDasha = currentMaha == _selectedGraha;

    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.fromLTRB(4, 12, 4, 8),
      decoration: const BoxDecoration(
        border: Border(
          top: BorderSide(color: AppColors.divider, width: 1),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          SizedBox(
            width: 108,
            height: 108,
            child: isCurrentDasha
                ? MahadashaProgressRing(
                    planet: _selectedGraha,
                    startIso: dasha?['mahadashaStartLong']?.toString(),
                    endIso: dasha?['mahadashaEndLong']?.toString(),
                    diameter: 108,
                  )
                : Center(
                    child: Container(
                      width: 88,
                      height: 88,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: const RadialGradient(
                          colors: [
                            Color(0x55F0D3A4),
                            Color(0x11F0D3A4),
                            Color(0x00F0D3A4),
                          ],
                        ),
                      ),
                      alignment: Alignment.center,
                      child: _grahaArtOrGlyph(_selectedGraha),
                    ),
                  ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                RichText(
                  text: TextSpan(
                    style: AppTypography.serif(const TextStyle(
                      fontSize: 24,
                      height: 1.15,
                      color: AppColors.textPrimary,
                    )),
                    children: [
                      TextSpan(text: '$_selectedGraha '),
                      TextSpan(
                        text: _grahaHindi[_selectedGraha] ?? '',
                        style: AppTypography.hindi(const TextStyle(
                          fontSize: 20,
                          color: AppColors.gold,
                        )),
                      ),
                    ],
                  ),
                ),
                if (place.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    place,
                    style: const TextStyle(
                      fontSize: 13,
                      color: AppColors.goldLight,
                    ),
                  ),
                ],
                const SizedBox(height: 3),
                Text(
                  _grahaNote(houseNum, isCurrentDasha),
                  style: const TextStyle(
                    fontSize: 14,
                    height: 1.4,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _grahaArtOrGlyph(String graha) {
    final idx = _grahaNames.indexOf(graha);
    final asset = ArtifactImages.grahaForIndex(idx);
    if (asset != null) {
      return SafeArtifactImage(
        asset,
        width: 70,
        height: 70,
        semanticLabel: graha,
      );
    }
    return Text(
      KundliChart.planetAbbr[graha] ?? '',
      style: AppTypography.serif(const TextStyle(
        fontSize: 32,
        color: AppColors.goldLight,
      )),
    );
  }

  String _grahaNote(int house, bool isCurrent) {
    if (isCurrent) return 'Your mahadasha now.';
    if (house == 0) return 'This graha isn\'t in the chart.';
    const notes = {
      1: 'The house of the self, body and first impression.',
      2: 'Family, savings, speech.',
      3: 'Siblings, drive, short journeys.',
      4: 'Home, mother, peace of mind.',
      5: 'Love, children, creative work.',
      6: 'Daily work, health, obstacles overcome.',
      7: 'Partnership, marriage, long contracts.',
      8: 'Hidden things, inheritance, deep change.',
      9: 'Teachers, faith, long travel.',
      10: 'Career, standing, visible work.',
      11: 'Gains, friends, elder siblings.',
      12: 'Expenses, rest, distant places.',
    };
    return notes[house] ?? '';
  }


  Widget _buildChartTab(UserProfile profile, String chartType, String label) {
    int ascIndex;
    Map<int, List<ChartPlanet>> planets;

    if (chartType == 'D1') {
      final ascSign = (_chartData?['ascendant'] as Map<String, dynamic>?)?['sign']?.toString() ?? 'Aries';
      ascIndex = KundliChart.signToIndex(ascSign);
      planets = _buildD1Planets();
    } else if (chartType == 'D9') {
      ascIndex = _getDivisionalAscendant('d9Navamsha');
      planets = _buildDivisionalPlanets('d9Navamsha');
    } else {
      ascIndex = _getDivisionalAscendant('d10Dasamsa');
      planets = _buildDivisionalPlanets('d10Dasamsa');
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // User info header
          _buildInfoHeader(profile)
              .animate().fadeIn(duration: 500.ms),

          const SizedBox(height: 20),

          // The Chart
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: AppColors.purpleAccent.withOpacity(0.2)),
              boxShadow: [
                BoxShadow(
                  color: AppColors.purpleAccent.withOpacity(0.05),
                  blurRadius: 20,
                  spreadRadius: 5,
                ),
              ],
            ),
            child: Column(
              children: [
                Text(
                  chartType == 'D1' ? 'Rashi Kundli (Birth Chart)'
                      : chartType == 'D9' ? 'Navamsha Chart (Marriage/Dharma)'
                      : 'Dasamsa Chart (Career)',
                  style: const TextStyle(
                    color: AppColors.goldLight,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'North Indian Style',
                  style: TextStyle(
                    color: AppColors.textMuted.withOpacity(0.7),
                    fontSize: 12,
                  ),
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  height: MediaQuery.of(context).size.width - 72,
                  child: KundliChart(
                    ascendantSignIndex: ascIndex,
                    housePlanets: planets,
                    chartLabel: label,
                  ),
                ),
              ],
            ),
          )
              .animate()
              .fadeIn(duration: 600.ms, delay: 200.ms)
              .scaleXY(begin: 0.95, end: 1.0, duration: 600.ms, delay: 200.ms),

          const SizedBox(height: 20),

          // Planet legend
          _buildPlanetLegend()
              .animate().fadeIn(duration: 500.ms, delay: 300.ms),

          const SizedBox(height: 20),

          // Show insights and details only for D1
          if (chartType == 'D1') ...[
            // Personalized Insights (the main value for users)
            _buildInsightsSection()
                .animate().fadeIn(duration: 500.ms, delay: 350.ms),

            const SizedBox(height: 16),

            // Dasha info
            _buildDashaCard()
                .animate().fadeIn(duration: 500.ms, delay: 400.ms),

            const SizedBox(height: 16),

            // Ascendant details
            _buildAscendantCard()
                .animate().fadeIn(duration: 500.ms, delay: 450.ms),

            const SizedBox(height: 16),

            // Planet details list
            _buildPlanetDetailsCard()
                .animate().fadeIn(duration: 500.ms, delay: 500.ms),

            const SizedBox(height: 32),
          ],

          if (chartType == 'D9') ...[
            _buildDivisionalInfo(
              'Navamsha reveals the deeper soul purpose, marriage compatibility, and dharmic path. '
              'A strong Navamsha can elevate a weak Rashi chart, and vice versa.',
              Icons.favorite_outline,
            ).animate().fadeIn(duration: 500.ms, delay: 400.ms),
            const SizedBox(height: 12),
            _buildDivisionalReadingCard(
              title: 'Your Navamsha Reading',
              icon: Icons.auto_awesome,
              accent: const Color(0xFFE91E63),
              insight: _navamshaInsight,
              loading: _navamshaLoading,
              error: _navamshaError,
              onRetry: _loadNavamshaInsight,
            ).animate().fadeIn(duration: 500.ms, delay: 500.ms),
            const SizedBox(height: 32),
          ],

          if (chartType == 'D10') ...[
            _buildDivisionalInfo(
              'Dasamsa reveals your career potential, professional achievements, and public reputation. '
              'The 10th house lord placement here is crucial for career success.',
              Icons.work_outline,
            ).animate().fadeIn(duration: 500.ms, delay: 400.ms),
            const SizedBox(height: 12),
            _buildDivisionalReadingCard(
              title: 'Your Career Reading',
              icon: Icons.auto_awesome,
              accent: AppColors.goldLight,
              insight: _careerInsight,
              loading: _careerLoading,
              error: _careerError,
              onRetry: _loadCareerInsight,
            ).animate().fadeIn(duration: 500.ms, delay: 500.ms),
            const SizedBox(height: 32),
          ],
        ],
      ),
    );
  }

  Widget _buildInfoHeader(UserProfile profile) {
    final asc = _chartData?['ascendant'] as Map<String, dynamic>?;
    final nakshatra = _chartData?['birthNakshatra']?.toString() ?? '';

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            AppColors.purpleAccent.withOpacity(0.1),
            Colors.transparent,
          ],
        ),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.divider),
      ),
      child: Row(
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: AppColors.purpleAccent.withOpacity(0.2),
            ),
            child: const Icon(Icons.auto_awesome, color: AppColors.goldLight, size: 22),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  profile.name.isNotEmpty ? profile.name : 'User',
                  style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${profile.dobFormatted} | ${profile.placeOfBirth}',
                  style: const TextStyle(color: AppColors.textMuted, fontSize: 12),
                ),
                if (asc != null)
                  Text(
                    'Lagna: ${asc['sign']} | Nakshatra: $nakshatra',
                    style: const TextStyle(color: AppColors.goldLight, fontSize: 12, fontWeight: FontWeight.w500),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildInsightsSection() {
    if (_insightsLoading) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.purpleAccent.withOpacity(0.2)),
        ),
        child: Column(
          children: [
            const SizedBox(
              width: 24, height: 24,
              child: CircularProgressIndicator(
                color: AppColors.purpleAccent,
                strokeWidth: 2,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'Analyzing your chart...',
              style: TextStyle(color: AppColors.textMuted.withOpacity(0.8), fontSize: 13),
            ),
          ],
        ),
      );
    }

    // Error state — show a friendly retry card instead of silent emptiness.
    // Without this branch the user just sees a blank chart screen after the
    // server fails or the user is offline.
    if (_insights.isEmpty) {
      if (_insightsError != null) {
        return Container(
          width: double.infinity,
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.error.withOpacity(0.3)),
          ),
          child: Column(
            children: [
              Icon(Icons.cloud_off_outlined,
                  color: AppColors.error.withOpacity(0.8), size: 28),
              const SizedBox(height: 10),
              Text(
                _insightsError!,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 13,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 14),
              SizedBox(
                height: 38,
                child: ElevatedButton.icon(
                  onPressed: _loadInsights,
                  icon: const Icon(Icons.refresh, size: 16),
                  label: const Text('Retry'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.purpleAccent,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      }
      return const SizedBox.shrink();
    }

    const insightConfig = {
      'PERSONALITY': {
        'icon': Icons.person_outline,
        'title': 'Your Personality',
        'color': 'purple',
      },
      'CAREER': {
        'icon': Icons.work_outline,
        'title': 'Career & Profession',
        'color': 'gold',
      },
      'RELATIONSHIPS': {
        'icon': Icons.favorite_outline,
        'title': 'Love & Relationships',
        'color': 'pink',
      },
      'STRENGTHS': {
        'icon': Icons.star_outline,
        'title': 'Your Strengths',
        'color': 'green',
      },
      'CHALLENGES': {
        'icon': Icons.shield_outlined,
        'title': 'Challenges & Remedies',
        'color': 'orange',
      },
    };

    Color _getColor(String colorName) {
      switch (colorName) {
        case 'purple': return AppColors.purpleLight;
        case 'gold': return AppColors.goldLight;
        case 'pink': return const Color(0xFFE91E63);
        case 'green': return AppColors.success;
        case 'orange': return const Color(0xFFF59E0B);
        default: return AppColors.purpleLight;
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Section header
        Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: AppColors.purpleAccent.withOpacity(0.15),
              ),
              child: const Icon(Icons.auto_awesome, color: AppColors.purpleLight, size: 18),
            ),
            const SizedBox(width: 12),
            const Text(
              'Your Chart Reading',
              style: TextStyle(
                color: AppColors.textPrimary,
                fontSize: 17,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Padding(
          padding: const EdgeInsets.only(left: 48),
          child: Text(
            'Personalized insights from your birth chart',
            style: TextStyle(color: AppColors.textMuted.withOpacity(0.7), fontSize: 12),
          ),
        ),
        const SizedBox(height: 16),

        // Insight cards
        ..._insights.entries.map((entry) {
          final config = insightConfig[entry.key];
          if (config == null) return const SizedBox.shrink();

          final iconData = config['icon'] as IconData;
          final title = config['title'] as String;
          final color = _getColor(config['color'] as String);

          return Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: color.withOpacity(0.2)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 32,
                        height: 32,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: color.withOpacity(0.15),
                        ),
                        child: Icon(iconData, color: color, size: 16),
                      ),
                      const SizedBox(width: 10),
                      Text(
                        title,
                        style: TextStyle(
                          color: color,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(
                    entry.value,
                    style: const TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 13,
                      height: 1.6,
                    ),
                  ),
                ],
              ),
            ),
          );
        }),
      ],
    );
  }

  Widget _buildPlanetLegend() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.divider),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Planet Abbreviations',
            style: TextStyle(color: AppColors.textSecondary, fontSize: 13, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 10,
            runSpacing: 8,
            children: [
              _legendChip('Su', 'Sun'),
              _legendChip('Mo', 'Moon'),
              _legendChip('Ma', 'Mars'),
              _legendChip('Me', 'Mercury'),
              _legendChip('Ju', 'Jupiter'),
              _legendChip('Ve', 'Venus'),
              _legendChip('Sa', 'Saturn'),
              _legendChip('Ra', 'Rahu'),
              _legendChip('Ke', 'Ketu'),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '(R) = Retrograde | Asc = Ascendant',
            style: TextStyle(color: AppColors.textMuted.withOpacity(0.7), fontSize: 11),
          ),
        ],
      ),
    );
  }

  Widget _legendChip(String abbr, String name) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: AppColors.purpleAccent.withOpacity(0.1),
        borderRadius: BorderRadius.circular(8),
      ),
      child: RichText(
        text: TextSpan(
          children: [
            TextSpan(
              text: '$abbr ',
              style: const TextStyle(color: AppColors.purpleLight, fontSize: 12, fontWeight: FontWeight.w600),
            ),
            TextSpan(
              text: name,
              style: const TextStyle(color: AppColors.textMuted, fontSize: 11),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDashaCard() {
    final dasha = _chartData?['dasha'] as Map<String, dynamic>? ?? {};
    final maha = dasha['mahadasha']?.toString() ?? 'Unknown';
    final mahaEnd = dasha['mahadashaEnd']?.toString() ?? '';
    // mahadashaStartLong is sent by the server as of the sky-daily
    // commit; older cached charts (saved before that server deploy)
    // don't have it. MahadashaProgressRing falls back to the planet's
    // fixed Vimshottari length when so, so the ring still renders.
    final mahaStartLong = dasha['mahadashaStartLong']?.toString();
    final mahaEndLong = dasha['mahadashaEndLong']?.toString();
    final antar = dasha['antardasha']?.toString() ?? 'Unknown';
    final antarEnd = dasha['antardashaEnd']?.toString() ?? '';
    final pratyantar = dasha['pratyantar']?.toString() ?? '';

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.goldLight.withOpacity(0.2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: AppColors.goldLight.withOpacity(0.15),
                ),
                child: const Icon(Icons.timeline, color: AppColors.goldLight, size: 18),
              ),
              const SizedBox(width: 12),
              const Text(
                'Current Dasha Period',
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          // Visual how-far-through-your-mahadasha ring. Sits above the
          // tabular rows so the user sees the shape first, details below.
          if (maha != 'Unknown')
            Center(
              child: MahadashaProgressRing(
                planet: maha,
                startIso: mahaStartLong,
                endIso: mahaEndLong,
              ),
            ),
          if (maha != 'Unknown') const SizedBox(height: 18),
          _dashaRow('Mahadasha', maha, mahaEnd),
          const SizedBox(height: 8),
          _dashaRow('Antardasha', antar, antarEnd),
          if (pratyantar.isNotEmpty) ...[
            const SizedBox(height: 8),
            _dashaRow('Pratyantar', pratyantar, ''),
          ],
          const SizedBox(height: 10),
          Text(
            'Dasha periods influence major life themes and events based on Vimshottari Dasha system.',
            style: TextStyle(color: AppColors.textMuted.withOpacity(0.7), fontSize: 11, height: 1.5),
          ),
        ],
      ),
    );
  }

  Widget _dashaRow(String label, String planet, String endDate) {
    return Row(
      children: [
        SizedBox(
          width: 90,
          child: Text(label, style: const TextStyle(color: AppColors.textMuted, fontSize: 12)),
        ),
        Expanded(
          child: Text(
            planet,
            style: const TextStyle(color: AppColors.purpleLight, fontSize: 14, fontWeight: FontWeight.w600),
          ),
        ),
        if (endDate.isNotEmpty)
          Text(
            'until $endDate',
            style: TextStyle(color: AppColors.textMuted.withOpacity(0.7), fontSize: 11),
          ),
      ],
    );
  }

  Widget _buildAscendantCard() {
    final asc = _chartData?['ascendant'] as Map<String, dynamic>? ?? {};
    final sign = asc['sign']?.toString() ?? 'Unknown';
    final degree = asc['degree']?.toString() ?? '';
    final nakshatra = asc['nakshatra']?.toString() ?? '';
    final lord = asc['lord']?.toString() ?? '';

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.goldLight.withOpacity(0.2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: AppColors.goldLight.withOpacity(0.15),
                ),
                child: const Icon(Icons.home_outlined, color: AppColors.goldLight, size: 18),
              ),
              const SizedBox(width: 12),
              const Text(
                'Lagna (Ascendant)',
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              _infoChip('Sign', sign, AppColors.goldLight),
              const SizedBox(width: 8),
              if (degree.isNotEmpty)
                _infoChip('Degree', '$degree\u00B0', AppColors.purpleLight),
              const SizedBox(width: 8),
              if (nakshatra.isNotEmpty)
                _infoChip('Nakshatra', nakshatra, AppColors.purpleLight),
            ],
          ),
          if (lord.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              'Lagna Lord: $lord',
              style: const TextStyle(color: AppColors.textMuted, fontSize: 12),
            ),
          ],
        ],
      ),
    );
  }

  Widget _infoChip(String label, String value, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withOpacity(0.1),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        children: [
          Text(label, style: TextStyle(color: AppColors.textMuted.withOpacity(0.7), fontSize: 9)),
          const SizedBox(height: 2),
          Text(value, style: TextStyle(color: color, fontSize: 13, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }

  Widget _buildPlanetDetailsCard() {
    final planets = _chartData?['planets'] as Map<String, dynamic>? ?? {};
    if (planets.isEmpty) return const SizedBox.shrink();

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.divider),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: AppColors.purpleAccent.withOpacity(0.15),
                ),
                child: const Icon(Icons.public, color: AppColors.purpleLight, size: 18),
              ),
              const SizedBox(width: 12),
              const Text(
                'Planetary Positions',
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          // Table header
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            decoration: BoxDecoration(
              color: AppColors.surfaceLight,
              borderRadius: BorderRadius.circular(8),
            ),
            child: const Row(
              children: [
                SizedBox(width: 70, child: Text('Planet', style: TextStyle(color: AppColors.textMuted, fontSize: 11, fontWeight: FontWeight.w600))),
                SizedBox(width: 70, child: Text('Sign', style: TextStyle(color: AppColors.textMuted, fontSize: 11, fontWeight: FontWeight.w600))),
                SizedBox(width: 40, child: Text('House', style: TextStyle(color: AppColors.textMuted, fontSize: 11, fontWeight: FontWeight.w600))),
                Expanded(child: Text('Nakshatra', style: TextStyle(color: AppColors.textMuted, fontSize: 11, fontWeight: FontWeight.w600))),
              ],
            ),
          ),
          const SizedBox(height: 4),
          ...planets.entries.map((entry) {
            final name = entry.key;
            final data = entry.value as Map<String, dynamic>;
            final sign = data['sign']?.toString() ?? '';
            final house = data['house']?.toString() ?? '';
            final nak = data['nakshatra']?.toString() ?? '';
            final isRetro = data['isRetrograde'] == true;

            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
              child: Row(
                children: [
                  SizedBox(
                    width: 70,
                    child: Row(
                      children: [
                        Text(
                          name,
                          style: const TextStyle(color: AppColors.textPrimary, fontSize: 12, fontWeight: FontWeight.w500),
                        ),
                        if (isRetro)
                          Text(
                            ' R',
                            style: TextStyle(color: AppColors.error.withOpacity(0.8), fontSize: 10, fontWeight: FontWeight.w700),
                          ),
                      ],
                    ),
                  ),
                  SizedBox(
                    width: 70,
                    child: Text(sign, style: const TextStyle(color: AppColors.purpleLight, fontSize: 12)),
                  ),
                  SizedBox(
                    width: 40,
                    child: Text(house, style: const TextStyle(color: AppColors.goldLight, fontSize: 12, fontWeight: FontWeight.w600)),
                  ),
                  Expanded(
                    child: Text(nak, style: const TextStyle(color: AppColors.textMuted, fontSize: 11)),
                  ),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _buildDivisionalInfo(String description, IconData icon) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.divider),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: AppColors.purpleLight, size: 20),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              description,
              style: const TextStyle(color: AppColors.textMuted, fontSize: 13, height: 1.6),
            ),
          ),
        ],
      ),
    );
  }

  /// Reading card for D9 / D10 tabs. Renders one of: spinner while
  /// loading, error + Retry button on failure, or the actual reading
  /// text. Shared between Navamsha and Career tabs to keep their
  /// behaviour identical.
  Widget _buildDivisionalReadingCard({
    required String title,
    required IconData icon,
    required Color accent,
    required String? insight,
    required bool loading,
    required String? error,
    required VoidCallback onRetry,
  }) {
    Widget body;
    if (loading) {
      body = Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2, color: accent),
            ),
            const SizedBox(width: 12),
            Text(
              'Reading your chart...',
              style: TextStyle(
                  color: AppColors.textMuted.withOpacity(0.8), fontSize: 13),
            ),
          ],
        ),
      );
    } else if (insight != null && insight.isNotEmpty) {
      body = Text(
        insight,
        style: const TextStyle(
            color: AppColors.textSecondary, fontSize: 13, height: 1.6),
      );
    } else {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            error ?? 'Reading not available yet.',
            style: TextStyle(
                color: AppColors.textMuted.withOpacity(0.9),
                fontSize: 13,
                height: 1.5),
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 34,
            child: ElevatedButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh, size: 14),
              label: const Text('Retry'),
              style: ElevatedButton.styleFrom(
                backgroundColor: accent,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10)),
              ),
            ),
          ),
        ],
      );
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: accent.withOpacity(0.2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: accent, size: 16),
              const SizedBox(width: 8),
              Text(title,
                  style: TextStyle(
                      color: accent,
                      fontSize: 14,
                      fontWeight: FontWeight.w600)),
            ],
          ),
          const SizedBox(height: 10),
          body,
        ],
      ),
    );
  }

  Widget _buildLoadingState() {
    return const Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          CircularProgressIndicator(
            color: AppColors.purpleAccent,
            strokeWidth: 2.5,
          ),
          SizedBox(height: 16),
          Text(
            'Calculating your birth chart...',
            style: TextStyle(color: AppColors.textMuted, fontSize: 14),
          ),
          SizedBox(height: 6),
          Text(
            'Analyzing planetary positions',
            style: TextStyle(color: AppColors.textMuted, fontSize: 12),
          ),
        ],
      ),
    );
  }

  Widget _buildErrorState() {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.cloud_off_rounded, color: AppColors.textMuted, size: 48),
          const SizedBox(height: 16),
          Text(_error ?? 'Error loading chart',
              style: const TextStyle(color: AppColors.textMuted, fontSize: 14)),
          const SizedBox(height: 12),
          TextButton(
            onPressed: _loadChart,
            child: const Text('Retry'),
          ),
        ],
      ),
    );
  }

  Widget _buildNoProfileScreen(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new, size: 20),
          onPressed: () => Navigator.pop(context),
        ),
        title: const Text('Kundli Chart'),
      ),
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.person_outline, size: 56, color: AppColors.textMuted.withOpacity(0.4)),
            const SizedBox(height: 16),
            const Text(
              'Birth details needed',
              style: TextStyle(color: AppColors.textPrimary, fontSize: 18),
            ),
            const SizedBox(height: 8),
            const Text(
              'Enter your birth details to generate\nyour Kundli chart',
              textAlign: TextAlign.center,
              style: TextStyle(color: AppColors.textMuted, fontSize: 14, height: 1.5),
            ),
            const SizedBox(height: 24),
            ElevatedButton(
              onPressed: () {
                Navigator.of(context).push(
                  MPageRoute(page: const UserDetailsScreen(), transition: MTransition.modal),
                );
              },
              child: const Text('Enter Details'),
            ),
          ],
        ),
      ),
    );
  }
}

/// North Indian kundli painter: outer square + diagonals + inner
/// diamond, with a soft red fill in the Lagna triangle (house 1,
/// top), rashi numbers in each house slot, and planet abbreviations
/// drawn at the far edge of each triangle/diamond.
///
/// All geometry is defined in a 340×340 base coordinate system that
/// mirrors the artifact's SVG viewBox, then scaled uniformly to the
/// paint size. Change a position here, not in the layout code.
class _KundliChartPainter extends CustomPainter {
  _KundliChartPainter({
    required this.ascendantRashiIndex,
    required this.housePlanets,
  });

  /// 0..11 — index of the rashi in house 1. Drives which number is
  /// drawn in each house slot (house N = (ascIndex + N - 1) % 12 + 1).
  final int ascendantRashiIndex;

  /// house (1..12) → list of planet abbreviations ("Su", "Mo", ...)
  final Map<int, List<ChartPlanet>> housePlanets;

  // Rashi-number anchor positions (from the artifact SVG), in 340 base.
  static const List<Offset> _rashiPos = [
    Offset(170, 152), // H1
    Offset(85, 72),   // H2
    Offset(70, 90),   // H3
    Offset(148, 175), // H4
    Offset(70, 260),  // H5
    Offset(85, 279),  // H6
    Offset(170, 198), // H7
    Offset(255, 279), // H8
    Offset(270, 260), // H9
    Offset(192, 175), // H10
    Offset(270, 90),  // H11
    Offset(255, 72),  // H12
  ];

  // Planet anchor positions per house — matches where the artifact
  // places planet text in each region (far edge of each triangle or
  // centre of each diamond). Multiple planets stack downward.
  static const List<Offset> _planetPos = [
    Offset(170, 42),  // H1 top diamond, upper edge
    Offset(85, 23),   // H2 upper-left triangle
    Offset(27, 90),   // H3 left-upper triangle
    Offset(85, 175),  // H4 left diamond centre
    Offset(27, 255),  // H5 left-lower triangle
    Offset(85, 320),  // H6 lower-left triangle
    Offset(170, 298), // H7 bottom diamond
    Offset(255, 320), // H8 lower-right triangle
    Offset(313, 255), // H9 right-lower triangle
    Offset(255, 175), // H10 right diamond centre
    Offset(313, 90),  // H11 right-upper triangle
    Offset(255, 23),  // H12 upper-right triangle
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width;
    final scale = s / 340.0;

    // Lagna fill (H1 = top centre diamond upper triangle).
    final lagna = Path()
      ..moveTo(0, 0)
      ..lineTo(340 * scale, 0)
      ..lineTo(170 * scale, 170 * scale)
      ..close();
    canvas.drawPath(
      lagna,
      Paint()
        ..style = PaintingStyle.fill
        ..color = const Color(0x3DD9472B), // red @ ~24% alpha
    );

    final stroke = Paint()
      ..color = AppColors.gold
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    // Outer square
    canvas.drawRect(Rect.fromLTWH(0, 0, 340 * scale, 340 * scale), stroke);
    // Diagonals
    canvas.drawLine(Offset.zero, Offset(340 * scale, 340 * scale), stroke);
    canvas.drawLine(Offset(340 * scale, 0), Offset(0, 340 * scale), stroke);
    // Inner diamond
    final diamond = Path()
      ..moveTo(170 * scale, 0)
      ..lineTo(340 * scale, 170 * scale)
      ..lineTo(170 * scale, 340 * scale)
      ..lineTo(0, 170 * scale)
      ..close();
    canvas.drawPath(diamond, stroke);

    // "Lagna" label inside H1.
    _drawText(
      canvas,
      'Lagna',
      Offset(170, 72) * scale,
      AppColors.goldLight,
      fontSize: 13 * scale,
      bold: true,
    );

    // Rashi numbers in each house (1..12).
    for (var h = 1; h <= 12; h++) {
      final rashi = ((ascendantRashiIndex + h - 1) % 12) + 1;
      _drawText(
        canvas,
        '$rashi',
        _rashiPos[h - 1] * scale,
        AppColors.textSecondary,
        fontSize: 12.5 * scale,
      );
    }

    // Planets per house, stacked.
    for (var h = 1; h <= 12; h++) {
      final list = housePlanets[h] ?? const [];
      if (list.isEmpty) continue;
      final base = _planetPos[h - 1] * scale;
      for (var i = 0; i < list.length; i++) {
        _drawText(
          canvas,
          list[i].abbr,
          base + Offset(0, 16 * scale * i),
          AppColors.textPrimary,
          fontSize: 14 * scale,
          bold: true,
        );
      }
    }
  }

  void _drawText(
    Canvas c,
    String text,
    Offset anchor,
    Color color, {
    double fontSize = 13,
    bool bold = false,
  }) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: color,
          fontSize: fontSize,
          fontWeight: bold ? FontWeight.w600 : FontWeight.w400,
          height: 1.0,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(c, anchor - Offset(tp.width / 2, tp.height / 2));
  }

  @override
  bool shouldRepaint(covariant _KundliChartPainter old) =>
      old.ascendantRashiIndex != ascendantRashiIndex ||
      !_mapEq(old.housePlanets, housePlanets);

  static bool _mapEq(
      Map<int, List<ChartPlanet>> a, Map<int, List<ChartPlanet>> b) {
    if (a.length != b.length) return false;
    for (final k in a.keys) {
      if (!b.containsKey(k)) return false;
      final la = a[k]!, lb = b[k]!;
      if (la.length != lb.length) return false;
      for (var i = 0; i < la.length; i++) {
        if (la[i].abbr != lb[i].abbr) return false;
      }
    }
    return true;
  }
}
