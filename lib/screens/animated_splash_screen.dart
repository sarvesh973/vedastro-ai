import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../theme/app_theme.dart';
import '../services/storage_service.dart';
import '../services/auth_service.dart';
import '../services/family_sync_service.dart';
import '../services/notification_service.dart';
import '../services/promo_config.dart';
import '../services/promo_service.dart';
import '../widgets/moksha_wordmark_image.dart';
import 'home_screen.dart';
import 'login_screen.dart';
import 'onboarding_screen.dart';
import 'user_details_screen.dart';
import 'language_selection_screen.dart';

/// Plays right after the native splash. Holds the Om-mandala in place,
/// then fades + shimmers in the "moksha" wordmark and tagline. After ~2.5s
/// it routes to the right starting screen (onboarding / login / home / etc).
class AnimatedSplashScreen extends ConsumerStatefulWidget {
  const AnimatedSplashScreen({super.key});

  @override
  ConsumerState<AnimatedSplashScreen> createState() =>
      _AnimatedSplashScreenState();
}

class _AnimatedSplashScreenState extends ConsumerState<AnimatedSplashScreen> {
  @override
  void initState() {
    super.initState();
    _scheduleRoute();
  }

  Future<void> _scheduleRoute() async {
    // Total intro: logo settle (200ms) + wordmark reveal (800ms) +
    // tagline reveal (700ms) + breathing pause (800ms) ≈ 2500ms.
    await Future.delayed(const Duration(milliseconds: 2500));
    if (!mounted) return;

    // Fresh-install family-sync. Pulls Firestore family docs into the
    // local list when it's empty but the user is signed in — this is
    // the only path that recovers family members on a new device /
    // reinstall. No-op otherwise. The result would come back into our
    // currentProfile provider automatically on the next splash tick,
    // but we also force-refresh the providers below.
    if (AuthService.isLoggedIn || StorageService.isLoggedIn) {
      await FamilySyncService.maybePullOnFirstRun();
    }

    final next = _resolveStartScreen();
    // A notification tap that cold-started the app is honoured only once
    // the user is actually home — pushing a reading on top of onboarding
    // or the login screen would strand them somewhere they cannot use.
    final pending =
        next is HomeScreen ? NotificationService.takePendingLaunchRoute() : null;
    Navigator.of(context).pushReplacement(
      PageRouteBuilder(
        pageBuilder: (_, __, ___) => next,
        transitionsBuilder: (_, animation, __, child) => FadeTransition(
          opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
          child: child,
        ),
        transitionDuration: const Duration(milliseconds: 600),
      ),
    );

    if (pending != null && mounted) {
      // Pushed on top of Home, not instead of it, so Back behaves the way
      // the user expects after following a notification.
      Navigator.of(context).pushNamed(pending);
      // A notification tap is an explicit request for something specific.
      // Covering it with a sales screen would answer a question the user
      // asked with one they did not.
      return;
    }

    // The launch promo goes here, after Home has replaced the splash, for
    // the same reason the notification route does: Home exists by now, so
    // the sheet sits over a real screen and dismissing it leaves the user
    // somewhere sensible rather than on a dead splash.
    //
    // Only over Home — never over onboarding, login or the birth-details
    // form. Someone mid-signup has no chart yet, so there is nothing the
    // Pass would unlock for them.
    //
    // On a FIRST launch there is no cached campaign config yet, and the
    // background refresh started in main() may not have landed — a cold
    // Render instance can take tens of seconds. Without this the first
    // launch always reads the defaults and shows nothing, so the promo
    // would silently need a second launch to appear.
    //
    // Waited only when nothing is cached, and capped, because the splash
    // has already spent 2.5s on its animation — this is dead time we can
    // spend rather than new delay. Every later launch reads the cache
    // and does not wait at all.
    if (!PromoConfig.hasCached) {
      await PromoConfig.refresh()
          .timeout(const Duration(seconds: 3), onTimeout: () {});
      if (!mounted) return;
    }

    // PromoService decides whether it shows at all: both feature flags,
    // the day-part slot, the dismissal pause, and the paying-user and
    // admin exclusions all live there. This is only the call site.
    if (next is HomeScreen && mounted && PromoService.shouldShowOnAppOpen()) {
      await PromoService.present(context);
    }
  }

  Widget _resolveStartScreen() {
    if (!StorageService.isOnboardingComplete) return const OnboardingScreen();
    if (!AuthService.isLoggedIn && !StorageService.isLoggedIn) {
      return const LoginScreen();
    }
    if (!StorageService.hasProfile) {
      return const UserDetailsScreen(fromOnboarding: true);
    }
    // Language is a first-run gate only AFTER onboarding + login +
    // profile are complete, so new users pick their language right
    // before they see the real app and never have to navigate back
    // through signup to change it. Once chosen, this is skipped.
    if (!StorageService.hasChosenLanguage) {
      return const LanguageSelectionScreen();
    }
    return const HomeScreen();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              // ─── Om-mandala logo ─────────────────────────────────
              // Same image used for the native splash → no flicker
              // when the framework hands off to this screen.
              Container(
                width: 160,
                height: 160,
                decoration: const BoxDecoration(shape: BoxShape.circle),
                clipBehavior: Clip.antiAlias,
                child: Image.asset(
                  'assets/icon/app_splash_logo.png',
                  fit: BoxFit.cover,
                ),
              )
                  .animate()
                  .scaleXY(
                    begin: 0.95,
                    end: 1.0,
                    duration: 600.ms,
                    curve: Curves.easeOutBack,
                  )
                  .then(delay: 200.ms)
                  // Subtle breathing glow that stays through the route.
                  .shimmer(
                    duration: 1800.ms,
                    color: AppColors.goldLight.withOpacity(0.35),
                  ),

              const SizedBox(height: 18),

              // ─── moksha wordmark + tagline (single asset) ───────
              // Same widget the home screen uses, so the brand
              // continuity from splash → home reads as a single
              // continuous shot. The asset bakes the wordmark and
              // tagline together; cropped + colour-inverted to read
              // on the dark cosmic background.
              const MokshaWordmarkImage(widthFactor: 0.78)
                  .animate()
                  .fadeIn(duration: 800.ms, delay: 400.ms)
                  .slideY(
                    begin: 0.3,
                    end: 0,
                    duration: 800.ms,
                    delay: 400.ms,
                    curve: Curves.easeOutCubic,
                  ),
            ],
          ),
        ),
      ),
    );
  }
}
