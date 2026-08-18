import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../core/services/hive_service.dart';
import '../../../core/services/notification_service.dart';
import '../../../core/services/tts_service.dart';
import '../../../core/theme/app_theme.dart';

/// Daily Medication Reminder screen.
///
/// Lets the caretaker (or patient) pick a daily time using [showTimePicker].
/// The chosen time is saved to the Hive preferences box so it survives
/// app restarts, and a recurring local notification is scheduled immediately.
/// All scheduling is strictly on-device — no cloud, no network calls.
class RemindersScreen extends StatefulWidget {
  const RemindersScreen({super.key});

  @override
  State<RemindersScreen> createState() => _RemindersScreenState();
}

class _RemindersScreenState extends State<RemindersScreen>
    with SingleTickerProviderStateMixin {
  static const int _notificationId = 42;

  TimeOfDay? _savedTime;
  bool _isSaving = false;

  late final AnimationController _cardCtrl;
  late final Animation<double> _cardAnim;

  @override
  void initState() {
    super.initState();
    _cardCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 700),
    );
    _cardAnim = CurvedAnimation(parent: _cardCtrl, curve: Curves.easeOutCubic);

    // Restore persisted reminder time from Hive.
    final savedHour = HiveService.instance.reminderHour;
    final savedMinute = HiveService.instance.reminderMinute;
    if (savedHour != null && savedMinute != null) {
      _savedTime = TimeOfDay(hour: savedHour, minute: savedMinute);
    }

    _cardCtrl.forward();
  }

  @override
  void dispose() {
    _cardCtrl.dispose();
    super.dispose();
  }

  // ── Actions ─────────────────────────────────────────────────────────────────

  Future<void> _pickTime() async {
    HapticFeedback.heavyImpact();
    final picked = await showTimePicker(
      context: context,
      initialTime: _savedTime ?? TimeOfDay.now(),
      helpText: 'Select daily reminder time',
      builder: (ctx, child) {
        // Force Material dark time picker to match the app theme.
        return Theme(
          data: ThemeData.dark().copyWith(
            colorScheme: const ColorScheme.dark(
              primary: AppTheme.primaryBlue,
              onPrimary: Colors.white,
              surface: AppTheme.darkCard,
              onSurface: AppTheme.textPrimary,
            ),
            timePickerTheme: TimePickerThemeData(
              backgroundColor: AppTheme.darkSurface,
              hourMinuteColor: AppTheme.darkCard,
              hourMinuteTextColor: AppTheme.textPrimary,
              dayPeriodColor: AppTheme.darkCard,
              dialBackgroundColor: AppTheme.darkCard,
              dialHandColor: AppTheme.primaryBlue,
              dialTextColor: AppTheme.textPrimary,
              entryModeIconColor: AppTheme.textSecondary,
              helpTextStyle: const TextStyle(color: AppTheme.textSecondary),
            ),
          ),
          child: child!,
        );
      },
    );

    if (picked == null || !mounted) return;
    await _saveAndSchedule(picked);
  }

  Future<void> _saveAndSchedule(TimeOfDay time) async {
    setState(() => _isSaving = true);

    // Request Android 13+ POST_NOTIFICATIONS permission.
    // Wrapped in a 5-second timeout to prevent an infinite spinner if the
    // system dialog stalls or is slow to respond.
    try {
      await NotificationService.instance
          .requestPermission()
          .timeout(const Duration(seconds: 5));
    } catch (_) {
      // Timeout or denial — continue anyway; the reminder may not fire
      // if permission was denied, but we should not block the user.
    }

    // Schedule the daily recurring notification.
    await NotificationService.instance.scheduleDailyReminder(
      id: _notificationId,
      title: '💊 Medication Reminder',
      body: 'Time to take your medication. Stay healthy!',
      hour: time.hour,
      minute: time.minute,
    );

    // Persist the time in Hive so it survives restarts.
    HiveService.instance.reminderHour = time.hour;
    HiveService.instance.reminderMinute = time.minute;

    if (mounted) {
      setState(() {
        _savedTime = time;
        _isSaving = false;
      });
      HapticFeedback.heavyImpact(); // strong confirmation buzz

      // TTS confirmation — fires after _isSaving = false so the UI is
      // already updated before the speech starts.
      TtsService.instance.speak(
        'Reminder successfully set for ${time.format(context)}.',
      );

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: AppTheme.accent.withValues(alpha: 0.9),
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12)),
          content: Row(
            children: [
              const Icon(Icons.alarm_on_rounded,
                  color: Colors.black, size: 18),
              const SizedBox(width: 8),
              Text(
                'Daily reminder set for ${time.format(context)}',
                style: const TextStyle(
                  color: Colors.black,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      );
    }
  }


  Future<void> _cancelReminder() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppTheme.darkCard,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Cancel Reminder',
            style: TextStyle(color: AppTheme.textPrimary)),
        content: const Text(
          'This will cancel your daily medication reminder. Continue?',
          style: TextStyle(color: AppTheme.textSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Keep',
                style: TextStyle(color: AppTheme.textSecondary)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Cancel Reminder',
                style: TextStyle(color: AppTheme.danger)),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      await NotificationService.instance.cancelReminder(_notificationId);
      HiveService.instance.reminderHour = null;
      HiveService.instance.reminderMinute = null;
      if (mounted) {
        setState(() => _savedTime = null);
        TtsService.instance.speak('Reminder cancelled.');
      }
    }
  }

  // ── Build ────────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.darkBackground,
      appBar: AppBar(
        backgroundColor: AppTheme.darkBackground,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded,
              color: AppTheme.textSecondary, size: 20),
          onPressed: () => Navigator.pop(context),
        ),
        title: const Text('Medication Reminders',
            style: AppTheme.headlineMedium),
        centerTitle: true,
      ),
      body: Stack(
        children: [
          // Ambient glow
          Positioned(
            top: -80,
            left: -60,
            child: Container(
              width: 300,
              height: 300,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [
                    AppTheme.warning.withValues(alpha: 0.08),
                    Colors.transparent,
                  ],
                ),
              ),
            ),
          ),

          SafeArea(
            child: FadeTransition(
              opacity: _cardAnim,
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 40),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _buildInfoBanner(),
                    const SizedBox(height: 24),
                    _buildTimeCard(),
                    const SizedBox(height: 20),
                    _buildPickButton(),
                    if (_savedTime != null) ...[
                      const SizedBox(height: 12),
                      _buildCancelButton(),
                    ],
                    const SizedBox(height: 32),
                    _buildHowItWorksCard(),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildInfoBanner() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppTheme.primaryBlue.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
            color: AppTheme.primaryBlue.withValues(alpha: 0.25), width: 1),
      ),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: const LinearGradient(
                colors: [AppTheme.warning, Color(0xFFFF8C00)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              boxShadow: [
                BoxShadow(
                  color: AppTheme.warning.withValues(alpha: 0.3),
                  blurRadius: 12,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: const Icon(Icons.alarm_rounded,
                color: Colors.black, size: 22),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Daily Medication Reminder',
                  style:
                      AppTheme.labelLarge.copyWith(color: AppTheme.textPrimary),
                ),
                const SizedBox(height: 4),
                Text(
                  'Set a time and we\'ll remind you every day — even when the app is closed.',
                  style: AppTheme.bodyMedium.copyWith(fontSize: 12),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTimeCard() {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 24),
      decoration: BoxDecoration(
        color: AppTheme.darkCard,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: _savedTime != null
              ? AppTheme.accent.withValues(alpha: 0.35)
              : AppTheme.darkBorder,
          width: 1.5,
        ),
        boxShadow: _savedTime != null
            ? [
                BoxShadow(
                  color: AppTheme.accent.withValues(alpha: 0.08),
                  blurRadius: 24,
                  spreadRadius: 2,
                ),
              ]
            : null,
      ),
      child: Column(
        children: [
          Icon(
            _savedTime != null
                ? Icons.alarm_on_rounded
                : Icons.alarm_off_rounded,
            size: 48,
            color:
                _savedTime != null ? AppTheme.accent : AppTheme.textDisabled,
          ),
          const SizedBox(height: 16),
          Text(
            _savedTime != null
                ? _savedTime!.format(context)
                : 'No Reminder Set',
            style: AppTheme.displayLarge.copyWith(
              fontSize: 40,
              color: _savedTime != null
                  ? AppTheme.textPrimary
                  : AppTheme.textDisabled,
              letterSpacing: 2,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            _savedTime != null
                ? 'Repeats daily at this time'
                : 'Tap the button below to schedule a reminder',
            style: AppTheme.bodyMedium.copyWith(fontSize: 12),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }

  Widget _buildPickButton() {
    return GestureDetector(
      onTap: _isSaving ? null : _pickTime,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        height: 58,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          gradient: LinearGradient(
            colors: _isSaving
                ? [AppTheme.darkCard, AppTheme.darkCard]
                : [AppTheme.primaryBlue, AppTheme.accent],
            begin: Alignment.centerLeft,
            end: Alignment.centerRight,
          ),
          boxShadow: _isSaving
              ? null
              : [
                  BoxShadow(
                    color: AppTheme.primaryBlue.withValues(alpha: 0.4),
                    blurRadius: 20,
                    offset: const Offset(0, 6),
                  ),
                ],
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (_isSaving)
              const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: AppTheme.textSecondary,
                ),
              )
            else ...[
              const Icon(Icons.schedule_rounded,
                  color: Colors.white, size: 22),
              const SizedBox(width: 10),
              Text(
                _savedTime != null ? 'Change Reminder Time' : 'Set Reminder Time',
                style: AppTheme.labelLarge.copyWith(
                  fontSize: 16,
                  color: Colors.white,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildCancelButton() {
    return TextButton.icon(
      onPressed: _cancelReminder,
      icon: const Icon(Icons.alarm_off_rounded,
          color: AppTheme.danger, size: 18),
      label: const Text(
        'Cancel Reminder',
        style: TextStyle(color: AppTheme.danger, fontWeight: FontWeight.w600),
      ),
    );
  }

  Widget _buildHowItWorksCard() {
    const steps = [
      (Icons.schedule_rounded, 'Pick a time', 'Choose the hour and minute that works best for your routine.'),
      (Icons.notifications_active_rounded, 'Get reminded', 'A notification fires daily at that exact time, even if MedScan is closed.'),
      (Icons.medication_rounded, 'Stay on track', 'Open the app to scan and confirm your medication — every single day.'),
    ];

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppTheme.darkSurface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppTheme.darkBorder, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('How it works',
              style: AppTheme.labelLarge.copyWith(fontSize: 13,
                  color: AppTheme.textSecondary)),
          const SizedBox(height: 16),
          ...steps.map((step) => Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: AppTheme.darkCard,
                        border: Border.all(
                            color: AppTheme.darkBorder, width: 1),
                      ),
                      child: Icon(step.$1,
                          color: AppTheme.accent, size: 18),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(step.$2,
                              style: AppTheme.labelLarge
                                  .copyWith(fontSize: 13)),
                          const SizedBox(height: 2),
                          Text(step.$3,
                              style: AppTheme.bodyMedium
                                  .copyWith(fontSize: 12)),
                        ],
                      ),
                    ),
                  ],
                ),
              )),
        ],
      ),
    );
  }
}
