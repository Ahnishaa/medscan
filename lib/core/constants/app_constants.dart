/// Application-wide constants for MedScan.
/// All processing is strictly on-device — no cloud, no external APIs.
class AppConstants {
  AppConstants._();

  // App identity
  static const String appName = 'MedScan';
  static const String appVersion = '1.0.0';

  // Hive box names
  static const String medicationBoxName = 'medications';
  static const String scanHistoryBoxName = 'scan_history';
  static const String settingsBoxName = 'settings';
  static const String preferencesBoxName = 'preferences';

  // Preference keys
  static const String keyTtsSpeechRate = 'tts_speech_rate';
  static const String keyEnableHaptics = 'enable_haptics';
  static const String keyPinHash = 'pin_hash';
  static const String keyReminderHour = 'reminder_hour';
  static const String keyReminderMinute = 'reminder_minute';

  // OCR throttle: minimum milliseconds between processed frames
  static const int ocrFrameThrottleMs = 500;

  // Fuzzy match confidence threshold (0.0–1.0).
  // Frames producing a match below this score are ignored.
  static const double matchConfidenceThreshold = 0.65;

  // Path to the bundled MOH medication JSON asset.
  static const String mohDatasetAssetPath = 'assets/data/moh_medications.json';

  // TTS settings
  static const double ttsVolume = 1.0;
  static const double ttsPitch = 1.0;
  static const double ttsRate = 0.5;
  static const String ttsLanguage = 'en-US';

  // PIN authentication (biometric removed)
  static const int pinLength = 4;

  // Scanner
  static const int scanConfidenceThreshold = 3; // frames must agree
}
