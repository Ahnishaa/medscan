import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/providers/settings_provider.dart';
import '../../../core/services/tts_service.dart';
import '../../../core/theme/app_theme.dart';

/// User preferences screen — speech rate, haptic feedback, and security.
///
/// All changes are persisted instantly to Hive via [settingsProvider] and
/// propagated to live services without requiring an app restart.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);

    return Scaffold(
      backgroundColor: AppTheme.darkBackground,
      body: Stack(
        children: [
          // ── Ambient glow ────────────────────────────────────────────────
          Positioned(
            bottom: -80,
            left: -60,
            child: Container(
              width: 280,
              height: 280,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [
                    AppTheme.primaryBlue.withValues(alpha: 0.10),
                    Colors.transparent,
                  ],
                ),
              ),
            ),
          ),

          SafeArea(
            child: Column(
              children: [
                // ── Top bar ─────────────────────────────────────────────
                _TopBar(),

                // ── Content ──────────────────────────────────────────────
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
                    children: [

                      // ════════════════════════════════════════════════════
                      // AUDIO SECTION
                      // ════════════════════════════════════════════════════
                      _SectionHeader(
                        icon: Icons.volume_up_rounded,
                        label: 'Audio',
                        color: AppTheme.primaryBlue,
                      ),
                      const SizedBox(height: 12),

                      // Speech rate slider
                      _SettingsCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                const Icon(Icons.speed_rounded,
                                    color: AppTheme.accent, size: 20),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text('Speech Rate',
                                          style: AppTheme.labelLarge),
                                      Text(
                                        'How fast the voice reads medication details',
                                        style: AppTheme.bodyMedium
                                            .copyWith(fontSize: 12),
                                      ),
                                    ],
                                  ),
                                ),
                                // Live rate badge
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 10, vertical: 4),
                                  decoration: BoxDecoration(
                                    color: AppTheme.primaryBlue
                                        .withValues(alpha: 0.15),
                                    borderRadius: BorderRadius.circular(20),
                                    border: Border.all(
                                        color: AppTheme.primaryBlue
                                            .withValues(alpha: 0.4)),
                                  ),
                                  child: Text(
                                    _formatRate(settings.ttsSpeechRate),
                                    style: AppTheme.labelLarge.copyWith(
                                      color: AppTheme.primaryBlue,
                                      fontSize: 13,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 16),
                            Row(
                              children: [
                                const Icon(Icons.snooze_rounded,
                                    color: AppTheme.textDisabled, size: 18),
                                Expanded(
                                  child: SliderTheme(
                                    data: SliderTheme.of(context).copyWith(
                                      activeTrackColor: AppTheme.primaryBlue,
                                      inactiveTrackColor: AppTheme.darkBorder,
                                      thumbColor: AppTheme.primaryBlue,
                                      overlayColor: AppTheme.primaryBlue
                                          .withValues(alpha: 0.15),
                                      trackHeight: 4,
                                      thumbShape: const RoundSliderThumbShape(
                                          enabledThumbRadius: 10),
                                    ),
                                    child: Slider(
                                      value: settings.ttsSpeechRate,
                                      min: 0.2,
                                      max: 1.0,
                                      divisions: 16,
                                      onChanged: (v) {
                                        notifier.updateSpeechRate(v);
                                      },
                                      onChangeEnd: (v) {
                                        // Preview the new rate immediately.
                                        TtsService.instance.speak(
                                            'Speech rate updated.');
                                      },
                                    ),
                                  ),
                                ),
                                const Icon(Icons.directions_run_rounded,
                                    color: AppTheme.textDisabled, size: 18),
                              ],
                            ),
                            // Tick labels
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 28),
                              child: Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Text('Slow',
                                      style: AppTheme.bodyMedium
                                          .copyWith(fontSize: 11)),
                                  Text('Normal',
                                      style: AppTheme.bodyMedium
                                          .copyWith(fontSize: 11)),
                                  Text('Fast',
                                      style: AppTheme.bodyMedium
                                          .copyWith(fontSize: 11)),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),

                      const SizedBox(height: 28),

                      // ════════════════════════════════════════════════════
                      // HAPTICS SECTION
                      // ════════════════════════════════════════════════════
                      _SectionHeader(
                        icon: Icons.vibration_rounded,
                        label: 'Haptics',
                        color: AppTheme.accent,
                      ),
                      const SizedBox(height: 12),

                      _SettingsCard(
                        child: Row(
                          children: [
                            Container(
                              width: 44,
                              height: 44,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: settings.enableHaptics
                                    ? AppTheme.accent.withValues(alpha: 0.12)
                                    : AppTheme.darkSurface,
                                border: Border.all(
                                    color: settings.enableHaptics
                                        ? AppTheme.accent
                                            .withValues(alpha: 0.4)
                                        : AppTheme.darkBorder),
                              ),
                              child: Icon(
                                Icons.vibration_rounded,
                                color: settings.enableHaptics
                                    ? AppTheme.accent
                                    : AppTheme.textDisabled,
                                size: 22,
                              ),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('Haptic Feedback',
                                      style: AppTheme.labelLarge),
                                  Text(
                                    'Vibrate on matches, PIN entry, and alerts',
                                    style: AppTheme.bodyMedium
                                        .copyWith(fontSize: 12),
                                  ),
                                ],
                              ),
                            ),
                            Switch(
                              value: settings.enableHaptics,
                              onChanged: (v) {
                                notifier.updateHaptics(v);
                                if (v) HapticFeedback.mediumImpact();
                              },
                              activeThumbColor: AppTheme.accent,
                              activeTrackColor:
                                  AppTheme.accent.withValues(alpha: 0.3),
                              inactiveThumbColor: AppTheme.textDisabled,
                              inactiveTrackColor: AppTheme.darkBorder,
                            ),
                          ],
                        ),
                      ),

                      const SizedBox(height: 28),

                      // ════════════════════════════════════════════════════
                      // SECURITY SECTION
                      // ════════════════════════════════════════════════════
                      _SectionHeader(
                        icon: Icons.security_rounded,
                        label: 'Security',
                        color: AppTheme.warning,
                      ),
                      const SizedBox(height: 12),

                      _SettingsCard(
                        child: Column(
                          children: [
                            _SecurityRow(
                              icon: Icons.fingerprint_rounded,
                              label: 'Biometric Authentication',
                              subtitle: 'Touch ID / Face ID gate on launch',
                              trailing: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 10, vertical: 4),
                                decoration: BoxDecoration(
                                  color:
                                      AppTheme.success.withValues(alpha: 0.12),
                                  borderRadius: BorderRadius.circular(20),
                                ),
                                child: Text(
                                  'Active',
                                  style: AppTheme.labelLarge.copyWith(
                                      color: AppTheme.success, fontSize: 12),
                                ),
                              ),
                            ),
                            Divider(
                                height: 1,
                                color: AppTheme.darkBorder,
                                indent: 58),
                            _SecurityRow(
                              icon: Icons.pin_outlined,
                              label: 'Reset PIN',
                              subtitle: 'Change your 6-digit fallback PIN',
                              trailing: const Icon(Icons.arrow_forward_ios,
                                  color: AppTheme.textSecondary, size: 16),
                              onTap: () => _showResetPinDialog(context),
                            ),
                          ],
                        ),
                      ),

                      const SizedBox(height: 28),

                      // ════════════════════════════════════════════════════
                      // DANGER ZONE
                      // ════════════════════════════════════════════════════
                      _SectionHeader(
                        icon: Icons.warning_amber_rounded,
                        label: 'Reset',
                        color: AppTheme.danger,
                      ),
                      const SizedBox(height: 12),

                      OutlinedButton.icon(
                        onPressed: () async {
                          await notifier.resetToDefaults();
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: const Text(
                                    'Preferences reset to defaults.'),
                                backgroundColor: AppTheme.darkCard,
                                behavior: SnackBarBehavior.floating,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                            );
                          }
                        },
                        icon: const Icon(Icons.restore_rounded, size: 18),
                        label: const Text('Reset All Preferences'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AppTheme.danger,
                          side: BorderSide(
                              color: AppTheme.danger.withValues(alpha: 0.5)),
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                          minimumSize: const Size(double.infinity, 0),
                        ),
                      ),

                      const SizedBox(height: 16),

                      // App version footer
                      Center(
                        child: Text(
                          'MedScan v1.0.0 · Built for accessibility',
                          style: AppTheme.bodyMedium.copyWith(fontSize: 11),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _formatRate(double rate) {
    if (rate <= 0.3) return 'Slow';
    if (rate <= 0.55) return 'Normal';
    if (rate <= 0.75) return 'Fast';
    return 'Very Fast';
  }

  void _showResetPinDialog(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppTheme.darkCard,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Reset PIN',
            style: TextStyle(color: AppTheme.textPrimary)),
        content: const Text(
          'PIN reset will require you to re-authenticate with biometrics. '
          'This feature will be available in a future update.',
          style: TextStyle(color: AppTheme.textSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('OK',
                style: TextStyle(color: AppTheme.primaryBlue)),
          ),
        ],
      ),
    );
  }
}

// ── Sub-widgets ───────────────────────────────────────────────────────────────

class _TopBar extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 20, 0),
      child: Row(
        children: [
          IconButton(
            icon: const Icon(Icons.arrow_back_ios_new_rounded,
                color: AppTheme.textSecondary, size: 20),
            tooltip: 'Back',
            onPressed: () => Navigator.pop(context),
          ),
          const SizedBox(width: 4),
          Text('Settings', style: AppTheme.headlineMedium.copyWith(fontSize: 20)),
          const Spacer(),
          const Icon(Icons.settings_rounded, color: AppTheme.accent, size: 22),
        ],
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;

  const _SectionHeader({
    required this.icon,
    required this.label,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, color: color, size: 16),
        const SizedBox(width: 8),
        Text(
          label.toUpperCase(),
          style: AppTheme.labelLarge.copyWith(
            fontSize: 11,
            letterSpacing: 1.4,
            color: color,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Container(
            height: 1,
            color: color.withValues(alpha: 0.2),
          ),
        ),
      ],
    );
  }
}

class _SettingsCard extends StatelessWidget {
  final Widget child;
  const _SettingsCard({required this.child});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppTheme.darkCard,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppTheme.darkBorder, width: 1),
      ),
      child: child,
    );
  }
}

class _SecurityRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String subtitle;
  final Widget trailing;
  final VoidCallback? onTap;

  const _SecurityRow({
    required this.icon,
    required this.label,
    required this.subtitle,
    required this.trailing,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: Row(
          children: [
            Icon(icon, color: AppTheme.textSecondary, size: 22),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: AppTheme.labelLarge.copyWith(fontSize: 14)),
                  const SizedBox(height: 2),
                  Text(subtitle,
                      style: AppTheme.bodyMedium.copyWith(fontSize: 12)),
                ],
              ),
            ),
            const SizedBox(width: 8),
            trailing,
          ],
        ),
      ),
    );
  }
}
