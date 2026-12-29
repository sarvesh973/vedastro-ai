import 'dart:async';
import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../config/api_config.dart';
import '../models/user_profile.dart';
import 'ai_service.dart';

/// Home-daily payload wrapper.
///
/// Mirrors the server's response shape from `POST /home/daily`
/// (lib/home-daily.js in vedastro-rag-server). Kept as a thin wrapper
/// rather than a full model so new server fields flow through without
/// a client update.
class HomeDaily {
  HomeDaily(this.raw, this.dateIst);
  final Map<String, dynamic> raw;
  final String dateIst;

  String get headline => (raw['headline'] ?? '').toString();
  List<String> get lines => List<String>.from(
      (raw['lines'] as List? ?? const <dynamic>[]).map((e) => e.toString()));
  int get checkableLine => (raw['checkableLine'] as num?)?.toInt() ?? -1;
  String get mulankToday => (raw['mulankToday'] ?? '').toString();
  Map<String, dynamic> get meta =>
      (raw['meta'] as Map?)?.cast<String, dynamic>() ?? const {};
  String get rule => (meta['rule'] ?? '').toString();
  String get moonSignNow =>
      (meta['facts'] as Map?)?['moonSignNow']?.toString() ?? '';
  String get moonNakshatraNow =>
      (meta['facts'] as Map?)?['moonNakshatraNow']?.toString() ?? '';
  int? get moonIllumination =>
      ((meta['facts'] as Map?)?['illumination'] as num?)?.toInt();
  bool get waxing => ((meta['facts'] as Map?)?['waxing'] ?? false) == true;
  bool get fallback => (meta['fallback'] ?? false) == true;
}

/// HomeDailyService: `/home/daily` + natal-chart caching.
///
/// `/home/daily` needs `birthNakshatra` + `birthRashi` which aren't on
/// UserProfile — they're computed by `/chart`. We fetch the chart
/// once, cache it in SharedPreferences, and reuse it for /home/daily
/// calls on subsequent app opens.
///
/// Two caches live here:
///   * `home_daily_chart_natal_v1_{uid}`:   {birthNakshatra, birthRashi,
///     lagna} — minimal; survives app restarts
///   * `home_daily_payload_v1_{uid}_{date}`: full /home/daily response
///     for today (ist). Lets the Home screen render instantly on
///     launch while the real call warms the server cache in the
///     background.
class HomeDailyService {
  static const String _natalPrefix = 'home_daily_chart_natal_v1_';
  static const String _payloadPrefix = 'home_daily_payload_v1_';

  /// IST calendar day in yyyy-mm-dd. IST because the server keys the
  /// same way — identical cache hits across time zones.
  static String currentIstDate() {
    // IST is UTC+05:30, no DST — safe to compute without a tz package.
    final nowUtc = DateTime.now().toUtc();
    final ist = nowUtc.add(const Duration(hours: 5, minutes: 30));
    return '${ist.year.toString().padLeft(4, '0')}-'
        '${ist.month.toString().padLeft(2, '0')}-'
        '${ist.day.toString().padLeft(2, '0')}';
  }

  /// Last detailed failure reason from the most recent fetchToday /
  /// _getNatal call. UI reads it to replace a generic "Couldn't read
  /// your chart" with a specific message (auth, 400, timeout, ...).
  /// Null when the last attempt succeeded or has not run yet.
  static String? lastErrorReason;

  /// Get the user's natal basics, calling /chart only on first use or
  /// when the saved profile birth data has changed.
  static Future<Map<String, String>?> _getNatal(UserProfile profile) async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) {
      lastErrorReason = 'Not signed in';
      return null;
    }
    final key = '$_natalPrefix$uid';
    final prefs = await SharedPreferences.getInstance();
    final cached = prefs.getString(key);
    if (cached != null) {
      try {
        final map = jsonDecode(cached) as Map<String, dynamic>;
        // Invalidate if the profile's DOB has changed since last chart.
        if (map['_dobKey'] == profile.dobFormatted) {
          return map.map((k, v) => MapEntry(k, v.toString()));
        }
      } catch (_) {}
    }

    // Miss → call /chart. Uses the same auth header pattern as the
    // rest of AiService.
    try {
      final url = Uri.parse('${ApiConfig.cloudFunctionBaseUrl}/chart');
      final headers = {
        'Content-Type': 'application/json',
        'Authorization':
            'Bearer ${await FirebaseAuth.instance.currentUser!.getIdToken()}',
      };
      final resp = await http
          .post(url,
              headers: headers,
              body: jsonEncode({
                'birthDate': profile.dobFormatted,
                // /chart rejects empty birthTime with 400, which breaks
                // the whole /home/daily chain. For a user who told us
                // "don't know", fall back to 12:00 noon so Moon's
                // nakshatra/rashi still compute (Moon is slow enough
                // that an approximate time is fine for a daily
                // read). The ascendant won't be accurate, so we flag
                // the request as timeApprox for the server's benefit.
                'birthTime': (profile.timeOfBirth?.trim().isEmpty ?? true)
                    ? '12:00'
                    : profile.timeOfBirth!.trim(),
                'timeApprox': (profile.timeOfBirth?.trim().isEmpty ?? true),
                // /chart requires lat+lon OR place. coordsOf only sends
                // lat+lon when the profile has them cached (new
                // profiles picked from the geo autocomplete do; older
                // profiles don't). Always include place as the
                // fallback so the server can geocode on its side
                // rather than returning 400.
                'place': profile.placeOfBirth,
                ...AiService.coordsOf(profile),
              }))
          .timeout(const Duration(seconds: 60));
      if (resp.statusCode != 200) {
        lastErrorReason =
            '/chart returned HTTP ${resp.statusCode}'
            '${resp.body.isNotEmpty ? ' — ${_shortErr(resp.body)}' : ''}';
        return null;
      }
      final data = jsonDecode(resp.body) as Map<String, dynamic>;
      final moon =
          (data['planets'] as Map?)?['Moon'] as Map<String, dynamic>?;
      final asc = data['ascendant'] as Map<String, dynamic>?;
      final nakshatra = data['birthNakshatra']?.toString() ??
          moon?['nakshatra']?.toString();
      // Server returns planetSummary entries as { sign, degree,
      // nakshatra, house, ... } — the rashi name lives under `sign`,
      // not `rashiName`. Previously we read rashiName and got null
      // on every call, so the whole /home/daily chain failed with
      // "response missing moon.nakshatra/rashi".
      final rashi =
          moon?['sign']?.toString() ?? moon?['rashiName']?.toString();
      final lagna = asc?['sign']?.toString() ?? asc?['rashiName']?.toString();
      if (nakshatra == null || rashi == null) {
        lastErrorReason = '/chart response missing moon.nakshatra/rashi';
        return null;
      }
      final natal = {
        'birthNakshatra': nakshatra,
        'birthRashi': rashi,
        'lagna': lagna ?? '',
        '_dobKey': profile.dobFormatted,
      };
      await prefs.setString(key, jsonEncode(natal));
      return natal;
    } on TimeoutException {
      lastErrorReason = '/chart timed out after 60s (server waking up)';
      return null;
    } catch (e) {
      lastErrorReason = '/chart error: ${e.toString().split('\n').first}';
      return null;
    }
  }

  /// Trim a server error body down to something readable in a UI
  /// snackbar — strip JSON wrapping and cap at 120 chars.
  static String _shortErr(String body) {
    String s = body.trim();
    try {
      final j = jsonDecode(s);
      if (j is Map && j['error'] != null) s = j['error'].toString();
    } catch (_) {}
    return s.length > 120 ? '${s.substring(0, 117)}…' : s;
  }

  /// Fetch (or return cached) today's home-daily payload.
  /// Fires /home/daily if cache miss; returns null on failure.
  static Future<HomeDaily?> fetchToday({
    required UserProfile profile,
    String language = 'english',
    bool force = false,
  }) async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) {
      lastErrorReason = 'Not signed in';
      return null;
    }
    final date = currentIstDate();
    final cacheKey = '$_payloadPrefix${uid}_$date';
    final prefs = await SharedPreferences.getInstance();

    if (!force) {
      final cached = prefs.getString(cacheKey);
      if (cached != null) {
        try {
          final result = HomeDaily(
              jsonDecode(cached) as Map<String, dynamic>, date);
          lastErrorReason = null;
          return result;
        } catch (_) {}
      }
    }

    final natal = await _getNatal(profile);
    if (natal == null) return null; // _getNatal already set lastErrorReason

    try {
      final url =
          Uri.parse('${ApiConfig.cloudFunctionBaseUrl}/home/daily');
      final headers = {
        'Content-Type': 'application/json',
        'Authorization':
            'Bearer ${await FirebaseAuth.instance.currentUser!.getIdToken()}',
      };
      final resp = await http
          .post(url,
              headers: headers,
              body: jsonEncode({
                'birthNakshatra': natal['birthNakshatra'],
                'birthRashi': natal['birthRashi'],
                'lagna': natal['lagna'],
                'language': language,
                ...AiService.coordsOf(profile),
                if (force) 'force': true,
              }))
          .timeout(const Duration(seconds: 60));
      if (resp.statusCode != 200) {
        lastErrorReason =
            '/home/daily returned HTTP ${resp.statusCode}'
            '${resp.body.isNotEmpty ? ' — ${_shortErr(resp.body)}' : ''}';
        return null;
      }
      final data = jsonDecode(resp.body) as Map<String, dynamic>;
      await prefs.setString(cacheKey, jsonEncode(data));
      lastErrorReason = null;
      return HomeDaily(data, date);
    } on TimeoutException {
      lastErrorReason = '/home/daily timed out after 60s (server waking up)';
      return null;
    } catch (e) {
      lastErrorReason = '/home/daily error: ${e.toString().split('\n').first}';
      return null;
    }
  }

  /// Read yesterday's cached payload if present. The "Yesterday we
  /// said" card uses this; absence means either a first-ever launch
  /// or a gap of 2+ days since the user last opened the app.
  ///
  /// Returns a {date, headline, lines, gap} shape: gap is the number
  /// of IST days between today and the found record (1 if yesterday,
  /// 2+ for longer absences).
  static Future<Map<String, dynamic>?> readPreviousFromLocal() async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return null;
    final prefs = await SharedPreferences.getInstance();
    final today = currentIstDate();
    // Look back up to 7 days to catch common gaps without scanning
    // every stored key.
    for (int gap = 1; gap <= 7; gap++) {
      final d = DateTime.parse(today).subtract(Duration(days: gap));
      final k = '$_payloadPrefix${uid}_${_fmt(d)}';
      final s = prefs.getString(k);
      if (s != null) {
        try {
          final m = jsonDecode(s) as Map<String, dynamic>;
          return {
            'date': _fmt(d),
            'headline': m['headline'] ?? '',
            'lines': (m['lines'] as List? ?? const <dynamic>[])
                .map((e) => e.toString())
                .toList(),
            'gap': gap,
          };
        } catch (_) {}
      }
    }
    return null;
  }

  /// Read yesterday's payload from Firestore. Falls back path for
  /// users who log in on a new device — they don't have prior days in
  /// local SharedPreferences, but the server has them in
  /// users/{uid}/daily/{date}.
  static Future<Map<String, dynamic>?> readPreviousFromFirestore() async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return null;
    try {
      final today = DateTime.parse(currentIstDate());
      final db = FirebaseFirestore.instance;
      // Up to 7 reads — bounded, cheap. Stops at the first hit.
      for (int gap = 1; gap <= 7; gap++) {
        final d = today.subtract(Duration(days: gap));
        final key = _fmt(d);
        final doc = await db.doc('users/$uid/daily/$key').get();
        if (doc.exists) {
          final data = doc.data() ?? {};
          final content = (data['content'] as Map?)?.cast<String, dynamic>() ??
              const {};
          return {
            'date': key,
            'headline': content['headline'] ?? '',
            'lines': (content['lines'] as List? ?? const <dynamic>[])
                .map((e) => e.toString())
                .toList(),
            'gap': gap,
          };
        }
      }
    } catch (_) {}
    return null;
  }

  static String _fmt(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';
}
