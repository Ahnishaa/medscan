import 'package:flutter_tts/flutter_tts.dart';
import '../constants/app_constants.dart';
import 'hive_service.dart';

/// Wraps [FlutterTts] into a singleton service used across MedScan.
/// Provides spoken feedback for the visually impaired without any network calls.
class TtsService {
  TtsService._();
  static final TtsService instance = TtsService._();

  late final FlutterTts _tts;
  bool _isSpeaking = false;

  bool get isSpeaking => _isSpeaking;

  /// Initialises the TTS engine. Call once in [main].
  Future<void> init() async {
    _tts = FlutterTts();

    await _tts.setLanguage(AppConstants.ttsLanguage);
    await _tts.setVolume(AppConstants.ttsVolume);
    await _tts.setPitch(AppConstants.ttsPitch);
    // Use the saved speech rate from preferences (falls back to default 0.5).
    await _tts.setSpeechRate(HiveService.instance.ttsSpeechRate);
    await _tts.awaitSpeakCompletion(true);

    // Restore any previously selected voice.
    final savedVoice = HiveService.instance.ttsVoiceName;
    if (savedVoice != null) {
      try {
        await _tts.setVoice({'name': savedVoice, 'locale': AppConstants.ttsLanguage});
      } catch (_) {
        // Voice may not be available on this device — ignore.
      }
    }

    _tts.setStartHandler(() => _isSpeaking = true);
    _tts.setCompletionHandler(() => _isSpeaking = false);
    _tts.setCancelHandler(() => _isSpeaking = false);
    _tts.setErrorHandler((_) => _isSpeaking = false);
  }

  /// Speaks [text] immediately, interrupting any ongoing speech.
  Future<void> speak(String text) async {
    if (text.trim().isEmpty) return;
    await _tts.stop();
    await _tts.speak(text);
  }

  /// Queues [text] only if the engine is idle.
  Future<void> speakIfIdle(String text) async {
    if (_isSpeaking) return;
    await speak(text);
  }

  /// Stops any ongoing speech.
  Future<void> stop() => _tts.stop();

  /// Updates the speech rate on the live TTS engine.
  /// Call this whenever the user changes the rate in Settings.
  Future<void> updateSpeechRate(double rate) => _tts.setSpeechRate(rate);

  /// Returns the list of available TTS voices on this device.
  /// Each entry is a Map with at least 'name' and 'locale' keys.
  /// Returns an empty list if the engine does not support voice enumeration.
  Future<List<Map>> getVoices() async {
    try {
      final raw = await _tts.getVoices;
      if (raw is List) {
        return raw.whereType<Map>().toList();
      }
    } catch (_) {}
    return [];
  }

  /// Applies [voice] to the live TTS engine and persists the selection.
  /// [voice] must be one of the maps returned by [getVoices].
  Future<void> setVoice(Map voice) async {
    try {
      await _tts.setVoice(Map<String, String>.from(
        voice.map((k, v) => MapEntry(k.toString(), v.toString())),
      ));
      final name = voice['name']?.toString();
      if (name != null) HiveService.instance.ttsVoiceName = name;
    } catch (_) {
      // Some engines reject unknown voice maps — fail silently.
    }
  }

  /// Reads a medication result with a clear, structured announcement.
  Future<void> announceMedication({
    required String name,
    required String dosage,
    required String instructions,
  }) async {
    final announcement =
        'Medication identified. $name. Dosage: $dosage. $instructions';
    await speak(announcement);
  }

  /// Reads an error message with a warning prefix.
  Future<void> announceError(String message) =>
      speak('Warning. $message');

  /// Announces that scanning has started.
  Future<void> announceScanStart() =>
      speak('Scanning started. Hold the camera steady over the medication label.');

  /// Announces that no text was found.
  Future<void> announceNoTextFound() =>
      speak('No text detected. Please move the camera closer to the label.');
}
