import 'package:speech_to_text/speech_to_text.dart';

/// Manages always-on, offline wake-word detection for MedScan.
///
/// Uses [SpeechToText] in continuous listen mode. When the recognised
/// text contains the wake word ("medscan"), [onWakeWord] is fired.
///
/// 100% on-device — [SpeechToText] on Android uses the device's built-in
/// speech recogniser (no cloud API calls required; set [onDevice: true]).
class VoiceService {
  VoiceService._();
  static final VoiceService instance = VoiceService._();

  final SpeechToText _stt = SpeechToText();

  bool _initialised = false;
  bool _listening = false;

  bool get isListening => _listening;

  /// The case-insensitive wake word that triggers [onWakeWord].
  static const String wakeWord = 'medscan';

  // ── Lifecycle ────────────────────────────────────────────────────────────────

  /// Initialises the STT engine. Returns `false` if the device does not
  /// support speech recognition or if the user denies the microphone permission.
  Future<bool> init() async {
    if (_initialised) return true;
    _initialised = await _stt.initialize(
      onError: (error) {
        // Transient errors (network timeout, etc.) are non-fatal.
        // We restart listening automatically after each utterance anyway.
      },
      debugLogging: false,
    );
    return _initialised;
  }

  /// Starts continuous wake-word listening.
  ///
  /// [onWakeWord] is called on the main isolate each time the wake word
  /// is detected. The listener automatically restarts after each utterance
  /// so detection is continuous.
  ///
  /// Pass [localeId] to match the device locale (default: en_US).
  Future<void> startListening({
    required void Function() onWakeWord,
    String localeId = 'en_US',
  }) async {
    if (!_initialised || _listening) return;
    _listening = true;
    _listenLoop(onWakeWord: onWakeWord, localeId: localeId);
  }

  /// Stops wake-word listening.
  Future<void> stopListening() async {
    _listening = false;
    await _stt.stop();
  }

  // ── Internal ─────────────────────────────────────────────────────────────────

  /// Repeatedly calls [_stt.listen] so detection is continuous.
  /// Each [listen] call ends after a short silence (pauseFor), then we
  /// restart immediately if [_listening] is still true.
  Future<void> _listenLoop({
    required void Function() onWakeWord,
    required String localeId,
  }) async {
    while (_listening) {
      if (_stt.isListening) {
        // Already listening — wait a beat before checking again.
        await Future.delayed(const Duration(milliseconds: 200));
        continue;
      }

      await _stt.listen(
        listenOptions: SpeechListenOptions(
          localeId: localeId,
          // Use the on-device recogniser where available (avoids any cloud call).
          onDevice: true,
          listenMode: ListenMode.dictation,
          // Stop after 3s of silence — then the loop immediately restarts.
          pauseFor: const Duration(seconds: 3),
        ),
        onResult: (result) {
          if (!_listening) return;
          final words = result.recognizedWords.toLowerCase();
          if (words.contains(wakeWord)) {
            onWakeWord();
          }
        },
      );

      // Brief pause between listen sessions to avoid tight looping.
      await Future.delayed(const Duration(milliseconds: 300));
    }
  }
}
