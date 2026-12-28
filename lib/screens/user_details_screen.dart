import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:intl/intl.dart';
import '../theme/app_theme.dart';
import '../models/user_profile.dart';
import '../providers/providers.dart';
import '../services/storage_service.dart';
import '../services/firestore_service.dart';
import '../widgets/location_autocomplete_field.dart';
import 'home_screen.dart';
import 'language_selection_screen.dart';

class UserDetailsScreen extends ConsumerStatefulWidget {
  final bool fromOnboarding;
  const UserDetailsScreen({super.key, this.fromOnboarding = false});

  @override
  ConsumerState<UserDetailsScreen> createState() => _UserDetailsScreenState();
}

class _UserDetailsScreenState extends ConsumerState<UserDetailsScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _placeController = TextEditingController();
  final _timeController = TextEditingController();

  // Set when the user picks a rough-time window instead of a precise
  // time. Local-only for now; carried in UI so we could later tag the
  // chart or warn the user that Lagna-dependent readings are
  // approximate.
  bool _timeIsApproximate = false;
  DateTime? _selectedDate;

  /// The place the user picked out of the suggestion list, when they did.
  ///
  /// Deliberately NOT required to continue. This is onboarding for a live
  /// app: refusing a typed place would turn a precision improvement into
  /// a signup drop-off. Picking a suggestion gets you an exact birthplace
  /// timezone; typing one falls back to the server's own geocode, exactly
  /// as before. The compat screen does require a pick, because there the
  /// whole result is a Moon comparison and there is no existing flow to
  /// protect.
  LocationSuggestion? _placePick;

  @override
  void dispose() {
    _nameController.dispose();
    _placeController.dispose();
    _timeController.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final date = await showDatePicker(
      context: context,
      initialDate: DateTime(2000, 1, 1),
      firstDate: DateTime(1940),
      lastDate: DateTime.now(),
      locale: const Locale('en', 'IN'),
      initialEntryMode: DatePickerEntryMode.calendarOnly,
      builder: (context, child) {
        return Theme(
          data: Theme.of(context).copyWith(
            colorScheme: const ColorScheme.dark(
              primary: AppColors.purpleAccent,
              surface: AppColors.surface,
              onSurface: AppColors.textPrimary,
            ),
            dialogTheme: const DialogThemeData(
              backgroundColor: AppColors.surface,
            ),
          ),
          child: child!,
        );
      },
    );
    if (date != null) {
      setState(() => _selectedDate = date);
    }
  }

  /// Rough-time-of-birth sheet. Five chips, one picks → fills the
  /// time field with a conventional mid-window time and marks the
  /// entry as approximate (local-only; the server treats it the same
  /// as any other time for now).
  Future<void> _showRoughTimeSheet() async {
    const options = [
      ('Dawn',      '04:00 – 08:00',  '06:00'),
      ('Morning',   '08:00 – 12:00',  '09:00'),
      ('Afternoon', '12:00 – 16:00',  '13:00'),
      ('Evening',   '16:00 – 20:00',  '18:00'),
      ('Night',     '20:00 – 04:00',  '21:00'),
    ];
    final picked = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'When were you born, roughly?',
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'We\'ll use a mid-window time. You can change it any time from your profile.',
                  style: TextStyle(
                    color: AppColors.textSecondary.withOpacity(0.9),
                    fontSize: 13,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 16),
                for (final (label, range, time) in options)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: InkWell(
                      onTap: () => Navigator.of(ctx).pop(time),
                      borderRadius: BorderRadius.circular(12),
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 14),
                        decoration: BoxDecoration(
                          color: AppColors.surfaceLight,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color:
                                AppColors.goldLight.withOpacity(0.15),
                          ),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    label,
                                    style: const TextStyle(
                                      color: AppColors.textPrimary,
                                      fontSize: 15,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    range,
                                    style: TextStyle(
                                      color: AppColors.textSecondary
                                          .withOpacity(0.85),
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Text(
                              time,
                              style: const TextStyle(
                                color: AppColors.goldLight,
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                const SizedBox(height: 4),
                Text(
                  'Birth time changes Lagna. A rough guess still puts you in the right 2-hour window most of the time.',
                  style: TextStyle(
                    color: AppColors.textMuted.withOpacity(0.9),
                    fontSize: 11,
                    fontStyle: FontStyle.italic,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
    if (picked != null && mounted) {
      setState(() {
        _timeController.text = picked;
        _timeIsApproximate = true;
      });
    }
  }

  Future<void> _pickTime() async {
    final time = await showTimePicker(
      context: context,
      initialTime: const TimeOfDay(hour: 6, minute: 0),
      builder: (context, child) {
        return Theme(
          data: Theme.of(context).copyWith(
            colorScheme: const ColorScheme.dark(
              primary: AppColors.purpleAccent,
              surface: AppColors.surface,
              onSurface: AppColors.textPrimary,
            ),
            dialogBackgroundColor: AppColors.surface,
          ),
          child: child!,
        );
      },
    );
    if (time != null) {
      setState(() {
        _timeController.text = time.format(context);
        _timeIsApproximate = false;
      });
    }
  }

  Future<void> _continue() async {
    if (_selectedDate == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('Please select your date of birth'),
          backgroundColor: AppColors.purpleSoft,
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
      );
      return;
    }

    if (_timeController.text.trim().isEmpty) {
      // Birth time is required: without it the server cannot compute
      // Lagna, houses, or dasha, and the LLM falls back to confident
      // hallucination. Blocking entry here is cheaper than letting a
      // user get a wrong reading and lose trust.
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('Please select your time of birth — needed for an accurate chart'),
          backgroundColor: AppColors.purpleSoft,
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
      );
      return;
    }

    if (_placeController.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('Please enter your place of birth'),
          backgroundColor: AppColors.purpleSoft,
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
      );
      return;
    }

    final profile = UserProfile(
      name: _nameController.text.trim(),
      dateOfBirth: _selectedDate!,
      // Birth time is now required (validated above).
      timeOfBirth: _timeController.text.trim(),
      placeOfBirth: _placeController.text.trim(),
      // Null unless a suggestion was actually picked, which is the only
      // state in which these agree with the text above.
      birthLat: _placePick?.lat,
      birthLon: _placePick?.lon,
      birthCountryCode: _placePick?.countryCode,
    );

    // Save profile locally + cloud.
    //  - First-time onboarding (no family entries yet) -> saveProfile
    //    appends and points active at the new entry.
    //  - "Add another profile" (already have at least one) -> use
    //    addNewProfile so we never overwrite the active entry. Without
    //    this, saveProfile's edit-in-place semantics would silently
    //    replace whichever profile is currently selected.
    if (StorageService.familyProfiles.isEmpty) {
      await StorageService.saveProfile(profile);
    } else {
      await StorageService.addNewProfile(profile);
    }
    ref.read(userProfileProvider.notifier).state = profile;
    ref.read(familyProfilesProvider.notifier).state =
        List.from(StorageService.familyProfiles);
    ref.read(activeProfileIndexProvider.notifier).state =
        StorageService.activeProfileIndex;
    // Clear chat for new profile
    ref.read(chatMessagesProvider.notifier).clear();
    FirestoreService.syncProfile(profile);

    if (widget.fromOnboarding) {
      // First-time profile setup. Next step in onboarding is the language
      // page (Pure English vs Hinglish) — UNLESS the user already chose
      // a language on a prior run (e.g. cloud-restored profile), in which
      // case skip straight to Home. The language screen routes to Home
      // itself once a choice is confirmed.
      final next = StorageService.hasChosenLanguage
          ? const HomeScreen()
          : const LanguageSelectionScreen();
      Navigator.of(context).pushAndRemoveUntil(
        PageRouteBuilder(
          pageBuilder: (context, animation, secondaryAnimation) => next,
          transitionsBuilder: (context, animation, secondaryAnimation, child) {
            return FadeTransition(
              opacity: CurvedAnimation(parent: animation, curve: Curves.easeInOut),
              child: child,
            );
          },
          transitionDuration: const Duration(milliseconds: 400),
        ),
        (_) => false,
      );
    } else {
      // From home -> go back to home
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        leading: widget.fromOnboarding
            ? const SizedBox()
            : IconButton(
                icon: const Icon(Icons.arrow_back_ios_new, size: 20),
                onPressed: () => Navigator.pop(context),
              ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 28),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 8),

              Text(
                'Your Birth Details',
                style: Theme.of(context).textTheme.displayMedium,
              )
                  .animate()
                  .fadeIn(duration: 500.ms)
                  .slideX(begin: -0.1, end: 0, duration: 500.ms),

              const SizedBox(height: 8),

              Text(
                'This helps us read your stars accurately',
                style: Theme.of(context).textTheme.bodyMedium,
              )
                  .animate()
                  .fadeIn(duration: 500.ms, delay: 100.ms),

              const SizedBox(height: 36),

              // Name field (optional)
              _buildLabel('Name', optional: true)
                  .animate()
                  .fadeIn(duration: 400.ms, delay: 200.ms),
              const SizedBox(height: 8),
              TextField(
                controller: _nameController,
                style: const TextStyle(color: AppColors.textPrimary, fontSize: 15),
                decoration: const InputDecoration(
                  hintText: 'Enter your name',
                  prefixIcon: Icon(Icons.person_outline, color: AppColors.textMuted, size: 20),
                ),
              )
                  .animate()
                  .fadeIn(duration: 400.ms, delay: 250.ms),

              const SizedBox(height: 24),

              // Date of Birth (required)
              _buildLabel('Date of Birth', optional: false)
                  .animate()
                  .fadeIn(duration: 400.ms, delay: 300.ms),
              const SizedBox(height: 8),
              GestureDetector(
                onTap: _pickDate,
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceLight,
                    borderRadius: BorderRadius.circular(14),
                    border: _selectedDate != null
                        ? Border.all(color: AppColors.purpleAccent.withOpacity(0.3))
                        : null,
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.calendar_today_outlined,
                          color: AppColors.textMuted, size: 20),
                      const SizedBox(width: 14),
                      Text(
                        _selectedDate != null
                            ? DateFormat('dd/MM/yyyy').format(_selectedDate!)
                            : 'Select your date of birth',
                        style: TextStyle(
                          color: _selectedDate != null
                              ? AppColors.textPrimary
                              : AppColors.textMuted,
                          fontSize: 15,
                        ),
                      ),
                    ],
                  ),
                ),
              )
                  .animate()
                  .fadeIn(duration: 400.ms, delay: 350.ms),

              const SizedBox(height: 24),

              // Time of Birth (required — needed for Lagna/houses/dasha)
              _buildLabel('Time of Birth', optional: false)
                  .animate()
                  .fadeIn(duration: 400.ms, delay: 400.ms),
              const SizedBox(height: 8),
              GestureDetector(
                onTap: _pickTime,
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceLight,
                    borderRadius: BorderRadius.circular(14),
                    border: _timeController.text.isNotEmpty
                        ? Border.all(color: AppColors.purpleAccent.withOpacity(0.3))
                        : null,
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.access_time_outlined,
                          color: AppColors.textMuted, size: 20),
                      const SizedBox(width: 14),
                      Text(
                        _timeController.text.isNotEmpty
                            ? _timeController.text
                            : 'Select time of birth',
                        style: TextStyle(
                          color: _timeController.text.isNotEmpty
                              ? AppColors.textPrimary
                              : AppColors.textMuted,
                          fontSize: 15,
                        ),
                      ),
                    ],
                  ),
                ),
              )
                  .animate()
                  .fadeIn(duration: 400.ms, delay: 450.ms),

              // "I don't know my exact time" branch — opens a sheet of
              // 5 rough-time windows (Dawn/Morning/Afternoon/Evening/
              // Night) each mapping to a sensible fixed time. The chart
              // still works — Lagna changes every ~2 hours, so a
              // same-window guess lands the user in their actual Lagna
              // most of the time. More precise entries via the time
              // picker above always win.
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: _showRoughTimeSheet,
                  icon: const Icon(Icons.help_outline,
                      color: AppColors.textMuted, size: 16),
                  label: const Text(
                    'I don\'t know my exact time',
                    style: TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      decoration: TextDecoration.underline,
                      decorationColor: AppColors.textMuted,
                    ),
                  ),
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 8, vertical: 4),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                ),
              ).animate().fadeIn(duration: 400.ms, delay: 500.ms),

              const SizedBox(height: 14),

              // Place of Birth (required) — uses OSM Nominatim suggestions
              // so users get a "type-ahead" experience like Uber/Swiggy.
              // Picking a suggestion also captures lat/lon for future
              // timezone-correct chart calculations.
              _buildLabel('Place of Birth', optional: false)
                  .animate()
                  .fadeIn(duration: 400.ms, delay: 500.ms),
              const SizedBox(height: 8),
              LocationAutocompleteField(
                controller: _placeController,
                hintText: 'Search city, town or village',
                // Typing after a pick invalidates the coordinates: they
                // would still describe the old selection while the text
                // says something else, and storing that pair is worse
                // than storing no coordinates at all.
                onChanged: (_) {
                  if (_placePick != null) setState(() => _placePick = null);
                },
                onSelected: (s) => setState(() => _placePick = s),
              )
                  .animate()
                  .fadeIn(duration: 400.ms, delay: 550.ms),

              const SizedBox(height: 48),

              // Continue Button
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: _continue,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.purpleAccent,
                    padding: const EdgeInsets.symmetric(vertical: 18),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  child: const Text(
                    'Continue',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                    ),
                  ),
                ),
              )
                  .animate()
                  .fadeIn(duration: 500.ms, delay: 650.ms)
                  .slideY(begin: 0.2, end: 0, duration: 500.ms, delay: 650.ms),

              const SizedBox(height: 40),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildLabel(String text, {required bool optional}) {
    return Row(
      children: [
        Text(
          text,
          style: const TextStyle(
            color: AppColors.textPrimary,
            fontSize: 14,
            fontWeight: FontWeight.w500,
          ),
        ),
        if (optional) ...[
          const SizedBox(width: 6),
          Text(
            '(optional)',
            style: TextStyle(
              color: AppColors.textMuted.withOpacity(0.6),
              fontSize: 12,
            ),
          ),
        ] else ...[
          const SizedBox(width: 4),
          const Text(
            '*',
            style: TextStyle(color: AppColors.purpleAccent, fontSize: 14),
          ),
        ],
      ],
    );
  }
}
