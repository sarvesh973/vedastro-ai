import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

/// Lightweight palm-image quality check.
///
/// Runs ENTIRELY on-device before the palm bytes go to the server,
/// catching three failure modes that otherwise burn a user's palm
/// quota on a reading they'd disbelieve anyway:
///
///   * Blurry  — Laplacian variance over the grayscale channel.
///                Below ~90 typically means camera shake or wrong
///                focus distance.
///   * Dark    — Mean luminance < 40/255 means the flash didn't
///                fire or the user is holding the hand in a shadow.
///   * No hand — Skin-tone pixel ratio (loose YCbCr test) below 15%
///                of the frame means the camera is probably pointed
///                at a surface, not a palm.
///
/// Downsamples the input to ~300×300 before analysis — any more
/// doesn't improve detection and the extra cycles matter on cheap
/// Android devices. The decode + analyze round trip is ~80–120ms on
/// a mid-range phone.
class PalmQualityReport {
  const PalmQualityReport({
    required this.laplacianVariance,
    required this.meanBrightness,
    required this.skinToneRatio,
    required this.width,
    required this.height,
  });

  final double laplacianVariance;
  final double meanBrightness;
  final double skinToneRatio;
  final int width;
  final int height;

  /// Empirically-chosen thresholds. Tune from real-user data once we
  /// have a UX-hostile dataset of bad palm shots.
  static const double kBlurryThreshold = 90;
  static const double kDarkThreshold = 40;
  static const double kNoHandThreshold = 0.15;

  bool get isBlurry => laplacianVariance < kBlurryThreshold;
  bool get isDark => meanBrightness < kDarkThreshold;
  bool get suspectedNoHand => skinToneRatio < kNoHandThreshold;
  bool get isAcceptable => !isBlurry && !isDark && !suspectedNoHand;

  /// Which problem dominates — the one to tell the user about first.
  /// 'blurry' outranks 'dark' outranks 'no_hand' because a blurry
  /// shot is nearly always the user's own correctable mistake, dark
  /// is sometimes the environment, and 'no hand' may be a false
  /// positive on genuinely odd lighting.
  String? get reasonCode {
    if (isBlurry) return 'blurry';
    if (isDark) return 'dark';
    if (suspectedNoHand) return 'no_hand';
    return null;
  }

  @override
  String toString() =>
      'PalmQualityReport(lap=${laplacianVariance.toStringAsFixed(1)}, '
      'brightness=${meanBrightness.toStringAsFixed(1)}, '
      'skin=${(skinToneRatio * 100).toStringAsFixed(1)}%, '
      'reason=$reasonCode)';
}

class PalmQuality {
  static const int _targetSide = 300;

  static Future<PalmQualityReport> analyze(File file) async {
    final bytes = await file.readAsBytes();
    return analyzeBytes(bytes);
  }

  /// Decode → downsample to ~300px long side → extract grayscale and
  /// RGB arrays → Laplacian variance + mean brightness + skin-tone
  /// ratio in one pass each.
  static Future<PalmQualityReport> analyzeBytes(Uint8List bytes) async {
    final codec = await ui.instantiateImageCodec(
      bytes,
      targetWidth: _targetSide,
      targetHeight: _targetSide,
    );
    final frame = await codec.getNextFrame();
    final img = frame.image;
    final byteData = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
    final w = img.width;
    final h = img.height;
    img.dispose();
    if (byteData == null) {
      return PalmQualityReport(
        laplacianVariance: 0,
        meanBrightness: 0,
        skinToneRatio: 0,
        width: w,
        height: h,
      );
    }
    final rgba = byteData.buffer.asUint8List();

    // One pass: grayscale array (for Laplacian + brightness) + skin-tone count.
    final gray = Uint8List(w * h);
    double brightSum = 0;
    int skinCount = 0;
    for (int i = 0, p = 0; i < rgba.length; i += 4, p++) {
      final r = rgba[i];
      final g = rgba[i + 1];
      final b = rgba[i + 2];
      // ITU-R BT.601 grayscale, integer approx (faster than doubles).
      final y = ((r * 77) + (g * 150) + (b * 29)) >> 8;
      gray[p] = y;
      brightSum += y;
      // Loose YCbCr skin test. Cb,Cr centers around (128, 128); skin
      // falls in a tight oval but a rectangle covers it well enough
      // for a "is this a hand" check.
      final cb = (-38 * r - 74 * g + 112 * b + 32768) >> 8;
      final cr = (112 * r - 94 * g - 18 * b + 32768) >> 8;
      if (cb >= 77 && cb <= 127 && cr >= 133 && cr <= 173) skinCount++;
    }
    final meanBrightness = brightSum / (w * h);
    final skinRatio = skinCount / (w * h);

    // Laplacian variance. 3×3 kernel on an interior crop (skip 1 px
    // border). Small kernel; the numbers are good enough and this is
    // the hot loop.
    double sum = 0;
    double sumSq = 0;
    int count = 0;
    for (int y = 1; y < h - 1; y++) {
      for (int x = 1; x < w - 1; x++) {
        final i = y * w + x;
        // [0 1 0; 1 -4 1; 0 1 0]
        final v = gray[i - w] + gray[i - 1] + gray[i + 1] + gray[i + w]
            - 4 * gray[i];
        sum += v;
        sumSq += v * v;
        count++;
      }
    }
    final mean = sum / count;
    final variance = (sumSq / count) - (mean * mean);

    return PalmQualityReport(
      laplacianVariance: math.max(0, variance),
      meanBrightness: meanBrightness,
      skinToneRatio: skinRatio,
      width: w,
      height: h,
    );
  }

  /// Human-facing copy for each failure mode. Kept short and specific
  /// — "retake" rather than "please try again" and a concrete reason
  /// so the user knows what to change. English only here; full i18n
  /// pulls the right string from the locale bundle at the call site.
  static ({String title, String body, String cta}) copyFor(String reason) {
    switch (reason) {
      case 'blurry':
        return (
          title: 'A little blurry',
          body:
              'The photo isn\'t sharp enough to read. Hold your hand steady, bring it closer, and tap to focus before capturing.',
          cta: 'Retake photo',
        );
      case 'dark':
        return (
          title: 'Too dark',
          body:
              'We couldn\'t see the lines clearly. Move toward a window or turn on a bright light, then try again.',
          cta: 'Retake photo',
        );
      case 'no_hand':
        return (
          title: 'We don\'t see a palm',
          body:
              'Center your open hand in the frame with your palm facing the camera and fingers spread.',
          cta: 'Retake photo',
        );
      default:
        return (
          title: 'Try again',
          body: 'Something didn\'t look right about this photo. Please retake it.',
          cta: 'Retake photo',
        );
    }
  }
}
