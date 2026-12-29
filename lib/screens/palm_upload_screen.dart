import 'dart:io';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:image_picker/image_picker.dart';
import '../theme/app_theme.dart';
import '../providers/providers.dart';
import '../services/ai_service.dart';
import '../services/storage_service.dart';
import '../services/analytics_service.dart';
import '../services/palm_quality.dart';
import '../utils/artifact_images.dart';
import 'dart:ui';
import '../widgets/moksha_bottom_nav.dart';
import 'palm_result_screen.dart';
import 'paywall_screen.dart';
import 'home_screen.dart';
import 'kundli_screen.dart';
import 'horoscope_screen.dart';

class PalmUploadScreen extends ConsumerStatefulWidget {
  const PalmUploadScreen({super.key});

  @override
  ConsumerState<PalmUploadScreen> createState() => _PalmUploadScreenState();
}

class _PalmUploadScreenState extends ConsumerState<PalmUploadScreen>
    with TickerProviderStateMixin {
  final ImagePicker _picker = ImagePicker();
  bool _isAnalyzing = false;

  /// Which hand the photo is of. Defaults to 'right' because most users are
  /// right-handed and the dominant hand shows what they have made of their
  /// potential — the more useful reading of the two. Sent to the server,
  /// which reads the two hands differently.
  String _selectedHand = 'right';
  String? _capturedImagePath;

  // Scanner animations
  late AnimationController _scanLineController;
  late AnimationController _pulseController;
  late AnimationController _gridController;
  int _scanPhase = 0;
  final List<_DetectionPoint> _detectionPoints = [];

  static const _phaseTexts = [
    'Scanning palm surface...',
    'Detecting heart line...',
    'Tracing life line...',
    'Analyzing head line...',
    'Reading fate line...',
    'Generating insights...',
  ];

  @override
  void initState() {
    super.initState();
    _scanLineController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2500),
    );
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2),
    )..repeat(reverse: true);
    _gridController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 3000),
    );

    // Palm reading is Standard/Premium only. If a Free or ₹49 Starter Pass
    // user opens this screen, show the paywall immediately so they can
    // upgrade — palm isn't part of their plan.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !StorageService.canDoPalmReading) {
        _showPaywall();
      }
    });
  }

  @override
  void dispose() {
    _scanLineController.dispose();
    _pulseController.dispose();
    _gridController.dispose();
    super.dispose();
  }

  /// Left/right toggle. The wording matters more than the control: users do
  /// not know why a palmist asks, and "what you were born with" versus "what
  /// you have made of it" is the actual distinction, not handedness trivia.
  /// Compact single-row toggle. Height matters here: this Column has no
  /// scroll view and relies on Spacers to fill the screen exactly, so
  /// anything tall enough to exhaust the Spacers pushes the camera and
  /// gallery buttons off the bottom, where they are clipped AND untappable.
  /// The first version was a two-line card and did exactly that.
  Widget _handSelector() {
    Widget option(String value, String label) {
      final selected = _selectedHand == value;
      return Expanded(
        child: GestureDetector(
          onTap: () => setState(() => _selectedHand = value),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            padding: const EdgeInsets.symmetric(vertical: 8),
            decoration: BoxDecoration(
              color: selected
                  ? AppColors.purpleAccent.withOpacity(0.22)
                  : Colors.white.withOpacity(0.04),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: selected
                    ? AppColors.purpleAccent.withOpacity(0.7)
                    : Colors.white.withOpacity(0.08),
              ),
            ),
            child: Text(
              label,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: selected
                    ? AppColors.textPrimary
                    : AppColors.textSecondary,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      );
    }

    return Row(
      children: [
        option('right', 'Right hand'),
        const SizedBox(width: 8),
        option('left', 'Left hand'),
      ],
    );
  }

  void _startScanAnimation() {
    _detectionPoints.clear();
    _scanPhase = 0;

    // Start scan line loop
    _scanLineController.repeat();
    _gridController.forward();

    // Add detection points progressively
    final random = Random();
    for (int i = 0; i < 12; i++) {
      Future.delayed(Duration(milliseconds: 800 + i * 600), () {
        if (!mounted || !_isAnalyzing) return;
        setState(() {
          _detectionPoints.add(_DetectionPoint(
            x: 0.15 + random.nextDouble() * 0.7,
            y: 0.15 + random.nextDouble() * 0.7,
            label: _getPointLabel(i),
          ));
        });
      });
    }

    // Cycle through scan phases
    for (int i = 0; i < _phaseTexts.length; i++) {
      Future.delayed(Duration(milliseconds: 1500 * i), () {
        if (!mounted || !_isAnalyzing) return;
        setState(() => _scanPhase = i);
      });
    }
  }

  String _getPointLabel(int index) {
    const labels = ['H', 'L', 'Hd', 'F', 'S', 'M', 'H', 'L', 'Hd', 'F', 'S', 'M'];
    return labels[index % labels.length];
  }

  /// Show a dismissible warning when the client-side quality check
  /// rejects a photo. No "upload anyway" escape hatch — the palm
  /// reading is only as good as the photo, and shipping a bad one
  /// just burns quota and trust.
  /// Rejected-photo warning. Rewritten to match RealPalmBlurry's
  /// softer voice — serif headline, one-line body, single "Take it
  /// again" CTA. The copy-for-reason lookup still drives the
  /// headline/body so blur / dark / no-hand each get their own text.
  Future<void> _showQualityWarning(String reason) async {
    final c = PalmQuality.copyFor(reason);
    await showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: AppColors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 22, 22, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                c.title,
                textAlign: TextAlign.center,
                style: AppTypography.serif(const TextStyle(
                  fontSize: 24,
                  height: 1.18,
                  letterSpacing: -0.3,
                  color: AppColors.textPrimary,
                )),
              ),
              const SizedBox(height: 8),
              Text(
                c.body,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 14,
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 18),
              SizedBox(
                height: 48,
                child: ElevatedButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.gold,
                    foregroundColor: AppColors.onGold,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: Text(
                    c.cta,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _pickImage(ImageSource source) async {
    if (!StorageService.canDoPalmReading) {
      _showPaywall();
      return;
    }

    try {
      final image = await _picker.pickImage(
        source: source,
        maxWidth: 1200,
        maxHeight: 1200,
        imageQuality: 85,
      );

      if (image == null) return;

      // Client-side quality gate BEFORE we burn the user's palm quota
      // on a blurry/dark/no-hand photo. See lib/services/palm_quality
      // for the Laplacian + brightness + skin-tone heuristics.
      final quality = await PalmQuality.analyze(File(image.path));
      if (!mounted) return;
      if (!quality.isAcceptable) {
        await _showQualityWarning(quality.reasonCode ?? 'blurry');
        return;
      }

      setState(() {
        _isAnalyzing = true;
        _capturedImagePath = image.path;
      });
      ref.read(palmImagePathProvider.notifier).state = image.path;

      // Start scanner animation
      _startScanAnimation();

      // Analyze palm in background. `_selectedHand` changes the reading:
      // the non-dominant hand is read as what a person was born with, the
      // dominant as what they have made of it.
      final result = await AiService.analyzePalm(image.path, hand: _selectedHand);
      ref.read(palmResultProvider.notifier).state = result;
      Analytics.palmReadingShown(usedChart: result.usedChart);

      await StorageService.incrementPalmReadings();
      ref.read(palmReadingsUsedProvider.notifier).state =
          StorageService.palmReadingsUsed;

      if (mounted) {
        // Small delay so user sees the "complete" state
        await Future.delayed(const Duration(milliseconds: 500));
        Navigator.of(context).pushReplacement(
          PageRouteBuilder(
            pageBuilder: (context, animation, secondaryAnimation) =>
                const PalmResultScreen(),
            transitionsBuilder:
                (context, animation, secondaryAnimation, child) {
              return FadeTransition(
                opacity: CurvedAnimation(
                    parent: animation, curve: Curves.easeInOut),
                child: child,
              );
            },
            transitionDuration: const Duration(milliseconds: 500),
          ),
        );
      }
    } on PalmValidationException catch (e) {
      // Show validation error clearly — NOT a palm or bad image
      setState(() {
        _isAnalyzing = false;
        _capturedImagePath = null;
      });
      _scanLineController.stop();
      _scanLineController.reset();
      if (mounted) {
        _showErrorDialog(e.message);
      }
    } catch (e) {
      setState(() {
        _isAnalyzing = false;
        _capturedImagePath = null;
      });
      _scanLineController.stop();
      _scanLineController.reset();
      if (mounted) {
        _showErrorDialog(
          e.toString().replaceAll('Exception: ', ''),
        );
      }
    }
  }

  void _showPaywall() {
    Navigator.of(context).push(
      PageRouteBuilder(
        pageBuilder: (context, animation, secondaryAnimation) =>
            const PaywallScreen(trigger: 'palm_limit'),
        transitionsBuilder: (context, animation, secondaryAnimation, child) {
          return SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0, 1),
              end: Offset.zero,
            ).animate(
                CurvedAnimation(parent: animation, curve: Curves.easeOut)),
            child: child,
          );
        },
        transitionDuration: const Duration(milliseconds: 400),
      ),
    );
  }

  void _showErrorDialog(String message) {
    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: AppColors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: AppColors.error.withOpacity(0.1),
                  border: Border.all(color: AppColors.error.withOpacity(0.3)),
                ),
                child: const Icon(Icons.back_hand_outlined, color: AppColors.error, size: 28),
              ),
              const SizedBox(height: 18),
              const Text(
                'Palm Not Detected',
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                message,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 14,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.surfaceLight,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  children: [
                    _tipRow(Icons.pan_tool_outlined, 'Open palm facing camera'),
                    const SizedBox(height: 8),
                    _tipRow(Icons.light_mode_outlined, 'Good lighting, no shadows'),
                    const SizedBox(height: 8),
                    _tipRow(Icons.center_focus_strong, 'Hold steady & close up'),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: () => Navigator.pop(ctx),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.purpleAccent,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  child: const Text('Try Again', style: TextStyle(fontWeight: FontWeight.w600)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _tipRow(IconData icon, String text) {
    return Row(
      children: [
        Icon(icon, size: 16, color: AppColors.purpleLight),
        const SizedBox(width: 10),
        Text(text, style: const TextStyle(color: AppColors.textSecondary, fontSize: 12)),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: MokshaBackground(
        highlightTop: 300,
        child: SafeArea(
          child: Column(
            children: [
              _buildHeader(context),
              Expanded(
                child: _isAnalyzing ? _buildScannerView() : _buildUploadUI(),
              ),
              MokshaBottomNav(
                current: MokshaTab.palm,
                onSelect: _onNav,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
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
          const Expanded(
            child: Text(
              'Palm reading',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
            ),
          ),
          const SizedBox(width: 44),
        ],
      ),
    );
  }

  void _onNav(MokshaTab tab) {
    if (tab == MokshaTab.palm) return;
    Widget? next;
    switch (tab) {
      case MokshaTab.home:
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
      case MokshaTab.today:
        next = const HoroscopeScreen();
        break;
      case MokshaTab.match:
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Match comes soon.'),
            duration: Duration(seconds: 2),
          ),
        );
        return;
      case MokshaTab.palm:
        return;
    }
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => next!),
    );
  }

  // ═══════════════════════════════════════════
  // SCANNER VIEW — premium sci-fi scanning overlay
  // ═══════════════════════════════════════════

  Widget _buildScannerView() {
    const cyan = Color(0xFF00E5FF);
    const neonPurple = Color(0xFFBB86FC);

    return Column(
      children: [
        const SizedBox(height: 12),

        // Scanner container
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(28),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  // ── Palm image ──
                  if (_capturedImagePath != null)
                    Image.file(
                      File(_capturedImagePath!),
                      fit: BoxFit.cover,
                    ),

                  // ── Vignette + tint overlay ──
                  Container(
                    decoration: BoxDecoration(
                      gradient: RadialGradient(
                        center: Alignment.center,
                        radius: 0.85,
                        colors: [
                          Colors.transparent,
                          AppColors.background.withOpacity(0.3),
                          AppColors.background.withOpacity(0.7),
                        ],
                        stops: const [0.3, 0.7, 1.0],
                      ),
                    ),
                  ),
                  // Subtle purple tint
                  Container(
                    color: const Color(0xFF7C3AED).withOpacity(0.08),
                  ),

                  // ── Radial circles (concentric rings) ──
                  AnimatedBuilder(
                    animation: _gridController,
                    builder: (context, child) {
                      return CustomPaint(
                        painter: _RadialGridPainter(
                          opacity: _gridController.value * 0.25,
                        ),
                      );
                    },
                  ),

                  // ── Scan line with trailing glow ──
                  AnimatedBuilder(
                    animation: _scanLineController,
                    builder: (context, child) {
                      return CustomPaint(
                        painter: _ScanLinePainter(
                          progress: _scanLineController.value,
                        ),
                      );
                    },
                  ),

                  // ── Detection points with crosshairs + pulse rings ──
                  ..._detectionPoints.asMap().entries.map((entry) {
                    final i = entry.key;
                    final point = entry.value;
                    return Positioned(
                      left: 0, top: 0, right: 0, bottom: 0,
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          return Stack(
                            children: [
                              Positioned(
                                left: constraints.maxWidth * point.x - 22,
                                top: constraints.maxHeight * point.y - 22,
                                child: _buildDetectionMarker(point.label, i),
                              ),
                            ],
                          );
                        },
                      ),
                    );
                  }),

                  // ── Corner brackets with glow ──
                  Positioned(top: 14, left: 14, child: _cornerBracket(0)),
                  Positioned(top: 14, right: 14, child: _cornerBracket(1)),
                  Positioned(bottom: 14, left: 14, child: _cornerBracket(2)),
                  Positioned(bottom: 14, right: 14, child: _cornerBracket(3)),

                  // ── Top: Frosted "ANALYZING" badge ──
                  Positioned(
                    top: 18, left: 0, right: 0,
                    child: Center(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(24),
                        child: BackdropFilter(
                          filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                            decoration: BoxDecoration(
                              color: AppColors.background.withOpacity(0.4),
                              borderRadius: BorderRadius.circular(24),
                              border: Border.all(
                                color: cyan.withOpacity(0.3),
                                width: 1,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                // Pulsing dot
                                Container(
                                  width: 8, height: 8,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: cyan,
                                    boxShadow: [
                                      BoxShadow(
                                        color: cyan.withOpacity(0.6),
                                        blurRadius: 8,
                                        spreadRadius: 2,
                                      ),
                                    ],
                                  ),
                                )
                                    .animate(onPlay: (c) => c.repeat(reverse: true))
                                    .scaleXY(begin: 0.8, end: 1.3, duration: 800.ms),
                                const SizedBox(width: 10),
                                Text(
                                  'ANALYZING',
                                  style: TextStyle(
                                    color: cyan,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 2.5,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ).animate().fadeIn(duration: 600.ms),
                  ),

                  // ── Bottom-left: Data readout ──
                  Positioned(
                    bottom: 16, left: 16,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: BackdropFilter(
                        filter: ImageFilter.blur(sigmaX: 8, sigmaY: 8),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                          decoration: BoxDecoration(
                            color: AppColors.background.withOpacity(0.35),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: neonPurple.withOpacity(0.2)),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                'DETECTED',
                                style: TextStyle(
                                  color: neonPurple.withOpacity(0.6),
                                  fontSize: 8,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 1.5,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '${_detectionPoints.length} points',
                                style: TextStyle(
                                  color: cyan,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  fontFamily: 'monospace',
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),

                  // ── Bottom-right: Line type readout ──
                  Positioned(
                    bottom: 16, right: 16,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: BackdropFilter(
                        filter: ImageFilter.blur(sigmaX: 8, sigmaY: 8),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                          decoration: BoxDecoration(
                            color: AppColors.background.withOpacity(0.35),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: neonPurple.withOpacity(0.2)),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                'SAMUDRIK',
                                style: TextStyle(
                                  color: neonPurple.withOpacity(0.6),
                                  fontSize: 8,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 1.5,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'Shastra AI',
                                style: TextStyle(
                                  color: cyan,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),

        const SizedBox(height: 20),

        // ── Phase info card ──
        Container(
          margin: const EdgeInsets.symmetric(horizontal: 24),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: AppColors.divider),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF7C3AED).withOpacity(0.08),
                blurRadius: 20,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Column(
            children: [
              // Phase text with icon
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    _getPhaseIcon(),
                    color: const Color(0xFF00E5FF),
                    size: 20,
                  ),
                  const SizedBox(width: 10),
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 400),
                    transitionBuilder: (child, animation) => FadeTransition(
                      opacity: animation,
                      child: SlideTransition(
                        position: Tween<Offset>(
                          begin: const Offset(0, 0.3),
                          end: Offset.zero,
                        ).animate(animation),
                        child: child,
                      ),
                    ),
                    child: Text(
                      _phaseTexts[_scanPhase.clamp(0, _phaseTexts.length - 1)],
                      key: ValueKey(_scanPhase),
                      style: const TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              // Progress bar
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: AnimatedBuilder(
                  animation: _scanLineController,
                  builder: (context, child) {
                    final progress = (_scanPhase + _scanLineController.value) / _phaseTexts.length;
                    return Stack(
                      children: [
                        Container(
                          height: 4,
                          decoration: BoxDecoration(
                            color: AppColors.surfaceLight,
                            borderRadius: BorderRadius.circular(6),
                          ),
                        ),
                        FractionallySizedBox(
                          widthFactor: progress.clamp(0.0, 1.0),
                          child: Container(
                            height: 4,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(6),
                              gradient: const LinearGradient(
                                colors: [Color(0xFF7C3AED), Color(0xFF00E5FF)],
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: const Color(0xFF00E5FF).withOpacity(0.4),
                                  blurRadius: 8,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
              const SizedBox(height: 10),
              Text(
                'Samudrik Shastra • Deep Analysis',
                style: TextStyle(
                  color: AppColors.textMuted.withOpacity(0.5),
                  fontSize: 11,
                  letterSpacing: 0.5,
                ),
              ),
            ],
          ),
        ),

        const SizedBox(height: 24),
      ],
    );
  }

  IconData _getPhaseIcon() {
    switch (_scanPhase) {
      case 0: return Icons.document_scanner_outlined;
      case 1: return Icons.favorite_outline;
      case 2: return Icons.spa_outlined;
      case 3: return Icons.psychology_outlined;
      case 4: return Icons.timeline_outlined;
      case 5: return Icons.auto_awesome;
      default: return Icons.document_scanner_outlined;
    }
  }

  Widget _buildDetectionMarker(String label, int index) {
    const cyan = Color(0xFF00E5FF);
    const neonPurple = Color(0xFFBB86FC);

    // Alternate cyan and purple for visual variety
    final color = index % 2 == 0 ? cyan : neonPurple;

    return SizedBox(
      width: 44,
      height: 44,
      child: Stack(
        alignment: Alignment.center,
        children: [
          // Expanding pulse ring
          Container(
            width: 44, height: 44,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: color.withOpacity(0.3), width: 1),
            ),
          )
              .animate(onPlay: (c) => c.repeat())
              .scaleXY(begin: 0.5, end: 1.5, duration: 1500.ms)
              .fadeOut(duration: 1500.ms),

          // Second ring (offset timing)
          Container(
            width: 36, height: 36,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: color.withOpacity(0.2), width: 1),
            ),
          )
              .animate(onPlay: (c) => c.repeat(), delay: 500.ms)
              .scaleXY(begin: 0.5, end: 1.4, duration: 1500.ms)
              .fadeOut(duration: 1500.ms),

          // Crosshair lines
          CustomPaint(
            size: const Size(28, 28),
            painter: _CrosshairPainter(color: color),
          ),

          // Center dot with glow
          Container(
            width: 10, height: 10,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: color,
              boxShadow: [
                BoxShadow(
                  color: color.withOpacity(0.6),
                  blurRadius: 10,
                  spreadRadius: 3,
                ),
              ],
            ),
          ),

          // Label
          Positioned(
            bottom: 0,
            right: 0,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
              decoration: BoxDecoration(
                color: AppColors.background.withOpacity(0.7),
                borderRadius: BorderRadius.circular(3),
              ),
              child: Text(
                label,
                style: TextStyle(
                  color: color,
                  fontSize: 7,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.5,
                ),
              ),
            ),
          ),
        ],
      ),
    )
        .animate()
        .scaleXY(begin: 0.0, end: 1.0, duration: 500.ms, curve: Curves.elasticOut);
  }

  Widget _cornerBracket(int corner) {
    return SizedBox(
      width: 32,
      height: 32,
      child: CustomPaint(
        painter: _CornerBracketPainter(corner: corner),
      ),
    )
        .animate().fadeIn(duration: 600.ms, delay: 200.ms)
        .then()
        .animate(onPlay: (c) => c.repeat(reverse: true))
        .fadeIn(begin: 0.6, duration: 2000.ms);
  }

  // ═══════════════════════════════════════════
  // UPLOAD UI
  // ═══════════════════════════════════════════

  Widget _buildUploadUI() {
    // RealPalmCamera layout: serif title + subtitle, 420-tall framed
    // viewfinder with corner brackets in gold (CustomPaint since the
    // artifact uses an SVG), three tip rows beneath, and a round
    // shutter button pinned to the bottom. The hand toggle is kept
    // above the shutter because the reading differs per hand — it
    // isn't in the artifact but removing it would change the result,
    // not just the look.
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight),
          child: IntrinsicHeight(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Column(
                children: [
                  const SizedBox(height: 6),
                  // Title + subtitle
                  Text(
                    'Show us your right palm',
                    textAlign: TextAlign.center,
                    style: AppTypography.serif(const TextStyle(
                      fontSize: 28,
                      height: 1.14,
                      letterSpacing: -0.4,
                      color: AppColors.textPrimary,
                    )),
                  ).animate().fadeIn(duration: 500.ms),
                  const SizedBox(height: 8),
                  const Text(
                    'Hold it flat inside the frame',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 15, color: AppColors.textSecondary),
                  ).animate().fadeIn(duration: 500.ms, delay: 100.ms),

                  const SizedBox(height: 20),

                  // Viewfinder frame — fixed height matching artboard
                  _PalmViewfinder(imagePath: _capturedImagePath)
                      .animate()
                      .fadeIn(duration: 500.ms, delay: 150.ms),

                  const SizedBox(height: 20),

                  // Three tip row
                  const _TipRow()
                      .animate()
                      .fadeIn(duration: 500.ms, delay: 250.ms),

                  const Spacer(),

                  _handSelector().animate().fadeIn(duration: 500.ms, delay: 350.ms),
                  const SizedBox(height: 14),

                  // Shutter button — 72px circle, gold ring + light-gold
                  // fill, matches the artifact's camera-style CTA.
                  Center(
                    child: _ShutterButton(
                      onTap: () => _pickImage(ImageSource.camera),
                    ),
                  ).animate().fadeIn(duration: 500.ms, delay: 400.ms),
                  const SizedBox(height: 12),

                  // Gallery fallback — the artifact assumes camera only;
                  // keeping gallery as an understated text link so the
                  // layout still reads as photo-first.
                  TextButton(
                    onPressed: () => _pickImage(ImageSource.gallery),
                    style: TextButton.styleFrom(
                      foregroundColor: AppColors.goldLight,
                    ),
                    child: const Text(
                      'Or pick from gallery',
                      style: TextStyle(fontSize: 14),
                    ),
                  ).animate().fadeIn(duration: 500.ms, delay: 500.ms),

                  const SizedBox(height: 6),

                  // Readings-left footer
                  Text(
                    StorageService.isPremium
                        ? 'Unlimited palm readings'
                        : '${StorageService.freePalmLimit - StorageService.palmReadingsUsed} free readings left',
                    style: const TextStyle(
                      color: AppColors.textMuted,
                      fontSize: 12,
                    ),
                  ).animate().fadeIn(duration: 500.ms, delay: 600.ms),

                  const SizedBox(height: 14),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// RealPalmCamera viewfinder — a 342×420 (max) rounded rectangle with
/// four L-shaped gold brackets. If a palm image has been picked it
/// shows that image fit-contain inside; otherwise the frame stays
/// empty and the gold brackets guide the user.
class _PalmViewfinder extends StatelessWidget {
  const _PalmViewfinder({required this.imagePath});
  final String? imagePath;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 420,
      constraints: const BoxConstraints(maxWidth: 342),
      decoration: BoxDecoration(
        color: AppColors.maroon,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: AppColors.divider, width: 1),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (imagePath != null)
            Opacity(
              opacity: 0.95,
              child: Image.file(File(imagePath!), fit: BoxFit.contain),
            )
          else
            const Center(
              child: SafeArtifactImage(
                ArtifactImages.palmRightHand,
                height: 340,
                fit: BoxFit.contain,
                opacity: 0.35,
                semanticLabel: 'Example right palm',
              ),
            ),
          CustomPaint(painter: _CornerBracketsPainter()),
        ],
      ),
    );
  }
}

class _CornerBracketsPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = AppColors.gold
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    const inset = 34.0;
    const arm = 28.0;
    const radius = 14.0;
    final w = size.width;
    final h = size.height;

    void drawCorner(double x, double y, int c) {
      final path = Path();
      switch (c) {
        case 0: // top-left
          path.moveTo(x, y + arm);
          path.lineTo(x, y + radius);
          path.quadraticBezierTo(x, y, x + radius, y);
          path.lineTo(x + arm, y);
          break;
        case 1: // top-right
          path.moveTo(x - arm, y);
          path.lineTo(x - radius, y);
          path.quadraticBezierTo(x, y, x, y + radius);
          path.lineTo(x, y + arm);
          break;
        case 2: // bottom-right
          path.moveTo(x, y - arm);
          path.lineTo(x, y - radius);
          path.quadraticBezierTo(x, y, x - radius, y);
          path.lineTo(x - arm, y);
          break;
        case 3: // bottom-left
          path.moveTo(x + arm, y);
          path.lineTo(x + radius, y);
          path.quadraticBezierTo(x, y, x, y - radius);
          path.lineTo(x, y - arm);
          break;
      }
      canvas.drawPath(path, paint);
    }

    drawCorner(inset, inset, 0);
    drawCorner(w - inset, inset, 1);
    drawCorner(w - inset, h - inset, 2);
    drawCorner(inset, h - inset, 3);
  }

  @override
  bool shouldRepaint(covariant _CornerBracketsPainter oldDelegate) => false;
}

/// Three-column tip row matching the artifact's Daylight / Fingers /
/// Fill-frame guidance. Icons are the closest Material counterparts
/// to the artifact's SVGs.
class _TipRow extends StatelessWidget {
  const _TipRow();

  @override
  Widget build(BuildContext context) {
    return Row(
      children: const [
        Expanded(child: _Tip(icon: Icons.wb_sunny_outlined, label: 'Daylight is best')),
        Expanded(child: _Tip(icon: Icons.back_hand_outlined, label: 'Fingers together')),
        Expanded(child: _Tip(icon: Icons.crop_free, label: 'Fill the frame')),
      ],
    );
  }
}

class _Tip extends StatelessWidget {
  const _Tip({required this.icon, required this.label});
  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Icon(icon, color: AppColors.gold, size: 22),
        const SizedBox(height: 6),
        Text(
          label,
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 13,
            height: 1.35,
            color: AppColors.textSecondary,
          ),
        ),
      ],
    );
  }
}

/// RealPalmCamera shutter — 72px circle, gold stroke outer ring, light-
/// gold inner disc. Taps open the camera.
class _ShutterButton extends StatelessWidget {
  const _ShutterButton({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(36),
      child: Container(
        width: 72,
        height: 72,
        padding: const EdgeInsets.all(5),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: AppColors.gold, width: 3),
        ),
        child: const DecoratedBox(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: AppColors.goldLight,
          ),
        ),
      ),
    );
  }
}

// ═══════════════════════════════════════════
// DETECTION POINT MODEL
// ═══════════════════════════════════════════

class _DetectionPoint {
  final double x; // 0.0 - 1.0
  final double y; // 0.0 - 1.0
  final String label;

  const _DetectionPoint({required this.x, required this.y, required this.label});
}

// ═══════════════════════════════════════════
// SCAN LINE PAINTER — neon glow with trailing gradient
// ═══════════════════════════════════════════

class _ScanLinePainter extends CustomPainter {
  final double progress;

  _ScanLinePainter({required this.progress});

  @override
  void paint(Canvas canvas, Size size) {
    final y = size.height * progress;
    const cyan = Color(0xFF00E5FF);
    const purple = Color(0xFF7C3AED);

    // Wide trailing glow zone ABOVE the scan line
    final trailHeight = size.height * 0.12;
    final trailPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Colors.transparent,
          cyan.withOpacity(0.03),
          cyan.withOpacity(0.08),
          cyan.withOpacity(0.15),
        ],
      ).createShader(Rect.fromLTWH(0, y - trailHeight, size.width, trailHeight));
    canvas.drawRect(Rect.fromLTWH(0, y - trailHeight, size.width, trailHeight), trailPaint);

    // Soft glow zone around scan line
    final glowPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Colors.transparent,
          purple.withOpacity(0.15),
          cyan.withOpacity(0.25),
          purple.withOpacity(0.15),
          Colors.transparent,
        ],
      ).createShader(Rect.fromLTWH(0, y - 20, size.width, 40));
    canvas.drawRect(Rect.fromLTWH(0, y - 20, size.width, 40), glowPaint);

    // Main scan line — bright cyan
    final linePaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.centerLeft,
        end: Alignment.centerRight,
        colors: [
          Colors.transparent,
          cyan.withOpacity(0.5),
          cyan.withOpacity(0.9),
          cyan,
          cyan.withOpacity(0.9),
          cyan.withOpacity(0.5),
          Colors.transparent,
        ],
        stops: const [0.0, 0.1, 0.3, 0.5, 0.7, 0.9, 1.0],
      ).createShader(Rect.fromLTWH(0, y - 1, size.width, 2))
      ..strokeWidth = 2;
    canvas.drawLine(Offset(0, y), Offset(size.width, y), linePaint);

    // Secondary thinner line slightly below
    final line2Paint = Paint()
      ..color = purple.withOpacity(0.3)
      ..strokeWidth = 0.5;
    canvas.drawLine(Offset(0, y + 4), Offset(size.width, y + 4), line2Paint);

    // Bright hotspot that moves along the scan line
    final dotX = size.width * ((progress * 3) % 1.0);
    final dotPaint = Paint()
      ..color = Colors.white.withOpacity(0.9)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6);
    canvas.drawCircle(Offset(dotX, y), 4, dotPaint);

    // Secondary hotspot (opposite direction)
    final dot2X = size.width * (1.0 - ((progress * 2.3) % 1.0));
    final dot2Paint = Paint()
      ..color = cyan.withOpacity(0.6)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4);
    canvas.drawCircle(Offset(dot2X, y), 3, dot2Paint);
  }

  @override
  bool shouldRepaint(covariant _ScanLinePainter oldDelegate) =>
      oldDelegate.progress != progress;
}

// ═══════════════════════════════════════════
// RADIAL GRID PAINTER — concentric circles + crosshair
// ═══════════════════════════════════════════

class _RadialGridPainter extends CustomPainter {
  final double opacity;

  _RadialGridPainter({required this.opacity});

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final maxR = size.width * 0.45;
    const cyan = Color(0xFF00E5FF);
    const purple = Color(0xFF7C3AED);

    // Concentric circles
    final circlePaint = Paint()
      ..color = purple.withOpacity(opacity * 0.4)
      ..strokeWidth = 0.5
      ..style = PaintingStyle.stroke;

    for (int i = 1; i <= 5; i++) {
      canvas.drawCircle(center, maxR * (i / 5), circlePaint);
    }

    // Vertical + horizontal crosshair through center
    final crossPaint = Paint()
      ..color = cyan.withOpacity(opacity * 0.2)
      ..strokeWidth = 0.5;
    canvas.drawLine(
      Offset(center.dx, 0), Offset(center.dx, size.height), crossPaint,
    );
    canvas.drawLine(
      Offset(0, center.dy), Offset(size.width, center.dy), crossPaint,
    );

    // Diagonal lines (subtle)
    final diagPaint = Paint()
      ..color = purple.withOpacity(opacity * 0.12)
      ..strokeWidth = 0.3;
    canvas.drawLine(Offset(0, 0), Offset(size.width, size.height), diagPaint);
    canvas.drawLine(Offset(size.width, 0), Offset(0, size.height), diagPaint);
  }

  @override
  bool shouldRepaint(covariant _RadialGridPainter oldDelegate) =>
      oldDelegate.opacity != opacity;
}

// ═══════════════════════════════════════════
// CROSSHAIR PAINTER — for detection markers
// ═══════════════════════════════════════════

class _CrosshairPainter extends CustomPainter {
  final Color color;

  _CrosshairPainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color.withOpacity(0.5)
      ..strokeWidth = 1.0
      ..strokeCap = StrokeCap.round;

    final cx = size.width / 2;
    final cy = size.height / 2;
    const gap = 5.0;
    const arm = 10.0;

    // Top
    canvas.drawLine(Offset(cx, cy - gap - arm), Offset(cx, cy - gap), paint);
    // Bottom
    canvas.drawLine(Offset(cx, cy + gap), Offset(cx, cy + gap + arm), paint);
    // Left
    canvas.drawLine(Offset(cx - gap - arm, cy), Offset(cx - gap, cy), paint);
    // Right
    canvas.drawLine(Offset(cx + gap, cy), Offset(cx + gap + arm, cy), paint);
  }

  @override
  bool shouldRepaint(covariant _CrosshairPainter oldDelegate) =>
      oldDelegate.color != color;
}

// ═══════════════════════════════════════════
// CORNER BRACKET PAINTER — glowing viewfinder
// ═══════════════════════════════════════════

class _CornerBracketPainter extends CustomPainter {
  final int corner;

  _CornerBracketPainter({required this.corner});

  @override
  void paint(Canvas canvas, Size size) {
    const cyan = Color(0xFF00E5FF);

    // Glow layer
    final glowPaint = Paint()
      ..color = cyan.withOpacity(0.3)
      ..strokeWidth = 4.0
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4);

    // Main line
    final mainPaint = Paint()
      ..color = cyan.withOpacity(0.8)
      ..strokeWidth = 2.0
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    const len = 14.0;

    for (final paint in [glowPaint, mainPaint]) {
      final path = Path();
      switch (corner) {
        case 0:
          path.moveTo(0, len);
          path.lineTo(0, 0);
          path.lineTo(len, 0);
          break;
        case 1:
          path.moveTo(size.width - len, 0);
          path.lineTo(size.width, 0);
          path.lineTo(size.width, len);
          break;
        case 2:
          path.moveTo(0, size.height - len);
          path.lineTo(0, size.height);
          path.lineTo(len, size.height);
          break;
        case 3:
          path.moveTo(size.width - len, size.height);
          path.lineTo(size.width, size.height);
          path.lineTo(size.width, size.height - len);
          break;
      }
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _CornerBracketPainter oldDelegate) => false;
}
