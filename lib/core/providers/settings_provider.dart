import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../services/hive_service.dart';
import '../services/tts_service.dart';

// ── State model ───────────────────────────────────────────────────────────────

/// Immutable snapshot of the user's current preferences.
class SettingsState {
  final double ttsSpeechRate;
  final bool enableHaptics;

  const SettingsState({
    this.ttsSpeechRate = 0.5,
    this.enableHaptics = true,
  });

  SettingsState copyWith({double? ttsSpeechRate, bool? enableHaptics}) {
    return SettingsState(
      ttsSpeechRate: ttsSpeechRate ?? this.ttsSpeechRate,
      enableHaptics: enableHaptics ?? this.enableHaptics,
    );
  }
}

// ── Notifier ─────────────────────────────────────────────────────────────────

/// Manages user preferences — reads from Hive on init, writes back on change,
/// and propagates updates to live services (TTS engine, haptic guard).
class SettingsNotifier extends StateNotifier<SettingsState> {
  SettingsNotifier()
      : super(SettingsState(
          ttsSpeechRate: HiveService.instance.ttsSpeechRate,
          enableHaptics: HiveService.instance.enableHaptics,
        ));

  /// Updates the TTS speech rate, persists it to Hive, and applies it to the
  /// live [TtsService] engine immediately — no restart required.
  Future<void> updateSpeechRate(double rate) async {
    HiveService.instance.ttsSpeechRate = rate;
    await TtsService.instance.updateSpeechRate(rate);
    state = state.copyWith(ttsSpeechRate: rate);
  }

  /// Toggles haptic feedback and persists the choice to Hive.
  void updateHaptics(bool enabled) {
    HiveService.instance.enableHaptics = enabled;
    state = state.copyWith(enableHaptics: enabled);
  }

  /// Resets both preferences to their factory defaults.
  Future<void> resetToDefaults() async {
    await updateSpeechRate(0.5);
    updateHaptics(true);
  }
}

// ── Provider ──────────────────────────────────────────────────────────────────

/// Global provider for user preferences. Consumed by [SettingsScreen] and any
/// widget that needs to gate haptic feedback on [SettingsState.enableHaptics].
final settingsProvider =
    StateNotifierProvider<SettingsNotifier, SettingsState>(
  (ref) => SettingsNotifier(),
);
