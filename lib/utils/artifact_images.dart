import 'package:flutter/widgets.dart';

/// Typed registry for the hand-painted artwork shipped with the app under
/// `assets/images/artifact/`. Every path is referenced through this class so
/// a typo surfaces at compile time, not at runtime.
class ArtifactImages {
  ArtifactImages._();

  static const String _base = 'assets/images/artifact';

  // Grahas — used by the kundli detail card, first insight and mulank.
  static const String grahaSun = '$_base/graha_sun.webp';
  static const String grahaMoon = '$_base/graha_moon.webp';
  static const String grahaMars = '$_base/graha_mars.webp';
  static const String grahaMercury = '$_base/graha_mercury.webp';
  static const String grahaJupiter = '$_base/graha_jupiter.webp';
  static const String grahaVenus = '$_base/graha_venus.webp';
  static const String grahaSaturn = '$_base/graha_saturn.webp';
  static const String grahaRahu = '$_base/graha_rahu.webp';
  static const String grahaKetu = '$_base/graha_ketu.webp';

  // Scenic / hero art.
  static const String homeBackground = '$_base/home_background.webp';
  static const String moonWaxing84 = '$_base/moon_waxing_84.webp';
  static const String nakshatraRohiniChariot =
      '$_base/nakshatra_rohini_chariot.webp';
  static const String chatPalmLeafDiya = '$_base/chat_palm_leaf_diya.webp';
  static const String palmRightHand = '$_base/palm_right_hand.webp';
  static const String matchSwansLotus = '$_base/match_swans_lotus.webp';
  static const String premiumRedLotus = '$_base/premium_red_lotus.webp';
  static const String questionUsedKonarkWheel =
      '$_base/question_used_konark_wheel.webp';

  // Lookup helpers.
  static const List<String> grahaByIndex = <String>[
    grahaSun,
    grahaMoon,
    grahaMars,
    grahaMercury,
    grahaJupiter,
    grahaVenus,
    grahaSaturn,
    grahaRahu,
    grahaKetu,
  ];

  /// Index 0..8 for Su..Ke per [grahaByIndex]; returns null for anything else
  /// so callers can fall back to their painted glyph.
  static String? grahaForIndex(int i) =>
      (i >= 0 && i < grahaByIndex.length) ? grahaByIndex[i] : null;

  /// Mulank 1..9 → graha image. Mapping follows the Chaldean numerology
  /// convention used in RealMulank: 1 Sun, 2 Moon, 3 Jupiter, 4 Rahu,
  /// 5 Mercury, 6 Venus, 7 Ketu, 8 Saturn, 9 Mars.
  static String? grahaForMulank(int mulank) {
    switch (mulank) {
      case 1:
        return grahaSun;
      case 2:
        return grahaMoon;
      case 3:
        return grahaJupiter;
      case 4:
        return grahaRahu;
      case 5:
        return grahaMercury;
      case 6:
        return grahaVenus;
      case 7:
        return grahaKetu;
      case 8:
        return grahaSaturn;
      case 9:
        return grahaMars;
      default:
        return null;
    }
  }
}

/// `Image.asset` with a safe fallback: if the file is missing from the bundle
/// or fails to decode, a blank `SizedBox` of the same box is rendered instead
/// of the framework's loud grey broken-image placeholder.
class SafeArtifactImage extends StatelessWidget {
  const SafeArtifactImage(
    this.asset, {
    super.key,
    this.width,
    this.height,
    this.fit,
    this.opacity,
    this.semanticLabel,
  });

  final String asset;
  final double? width;
  final double? height;
  final BoxFit? fit;
  final double? opacity;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final Widget img = Image.asset(
      asset,
      width: width,
      height: height,
      fit: fit,
      semanticLabel: semanticLabel,
      errorBuilder: (_, __, ___) => SizedBox(width: width, height: height),
    );
    if (opacity == null) return img;
    return Opacity(opacity: opacity!.clamp(0.0, 1.0), child: img);
  }
}
