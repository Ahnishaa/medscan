import 'package:flutter/services.dart';
import 'package:speech_to_text/speech_to_text.dart';
import 'package:url_launcher/url_launcher.dart';
import 'hive_service.dart';
import 'tts_service.dart';

/// Conversational voice command service for MedScan.
///
/// Provides push-to-talk voice control. When [startCommandListen] is called
/// (e.g. user taps the mic button), the STT engine listens for a single
/// utterance and fires one of the registered intent callbacks.
///
/// Supported intents
/// -----------------
/// | Keywords                              | Intent               |
/// |---------------------------------------|----------------------|
/// | "scan", "start", "read"               | [onScan]             |
/// | "stop", "pause"                       | [onStop]             |
/// | "help", "sos", "emergency"            | → SOS call           |
/// | "what is this", "details", "info"     | → [onDetails]        |
/// | "commands", "what can you do"         | → TTS command list   |
///
/// Audio + haptic feedback
/// -----------------------
/// • Listening start  → TTS "Listening" + `heavyImpact`
/// • Listening stop   → `selectionClick`
/// • Command matched  → `heavyImpact` + intent-specific TTS
/// • No speech / fail → TTS "Sorry, I didn't catch that." + `vibrate`
///
/// All speech recognition is 100 % on-device (`onDevice: true`).
class VoiceService {
  VoiceService._();
  static final VoiceService instance = VoiceService._();

  final SpeechToText _stt = SpeechToText();

  bool _initialised = false;
  bool _listening    = false;

  bool get isListening => _listening;

  // ── Wake-word compat (kept for legacy callers) ────────────────────────────
  static const String wakeWord = 'medscan';

  // ── Intents ───────────────────────────────────────────────────────────────

  static const _scanKeywords    = ['scan', 'start', 'read', 'begin', 'go'];
  static const _stopKeywords    = ['stop', 'pause', 'cancel', 'end'];
  static const _sosKeywords     = ['help', 'sos', 'emergency', 'call'];
  static const _detailKeywords  = ['what is this', 'details', 'info',
                                    'what medication', 'tell me', 'describe'];
  static const _commandKeywords = ['commands', 'what can you do',
                                    'what do you do', 'assist'];

  static const _helpMessage =
      'Available commands: '
      'Say "scan" or "start" to begin scanning a medication label. '
      'Say "stop" or "pause" to stop scanning. '
      'Say "details" or "what is this" to hear the last medication found. '
      'Say "SOS" or "emergency" to call your caretaker. '
      'Say "help" to hear this message again.';

  /// Holds the last matched medication announcement for the "details" chatbot intent.
  String? lastMedicationAnnouncement;

  // ── Lifecycle ─────────────────────────────────────────────────────────────

  /// Initialises the STT engine. Must be called once before [startCommandListen].
  /// Returns `false` if the device has no speech recognition or mic permission
  /// was denied.
  Future<bool> init() async {
    if (_initialised) return true;
    _initialised = await _stt.initialize(
      onError: (_) {/* non-fatal — handled per-session in startCommandListen */},
      debugLogging: false,
    );
    return _initialised;
  }

  // ── Push-to-talk command listen ───────────────────────────────────────────

  /// Starts a **single-utterance** command listen session.
  ///
  /// Call this when the user taps the microphone button.
  ///
  /// [onScan]    — fires when a "scan / start / read" intent is detected.
  /// [onStop]    — fires when a "stop / pause" intent is detected.
  /// [onDetails] — fires when a "details / what is this" intent is detected.
  /// [localeId]  — BCP-47 locale for the recogniser (default: `en_US`).
  Future<void> startCommandListen({
    required VoidCallback onScan,
    required VoidCallback onStop,
    VoidCallback? onDetails,
    String localeId = 'en_US',
  }) async {
    if (!_initialised) {
      await TtsService.instance.speak(
        'Microphone not available. Please check permissions.',
      );
      return;
    }
    if (_listening) return; // already in a session

    _listening = true;

    // Auditory + haptic: listening begins
    HapticFeedback.heavyImpact();
    await TtsService.instance.speak('Listening.');

    final bool started = await _stt.listen(
      listenOptions: SpeechListenOptions(
        localeId: localeId,
        onDevice: true,
        listenMode: ListenMode.confirmation,
        // Stop automatically after 5 s of silence.
        pauseFor: const Duration(seconds: 5),
      ),
      onResult: (result) async {
        if (!result.finalResult) return; // wait for final transcript
        final words = result.recognizedWords.toLowerCase().trim();
        _listening = false;

        HapticFeedback.selectionClick(); // listening stopped

        if (words.isEmpty) {
          await _noSpeechFallback();
          return;
        }

        // ── Intent matching ────────────────────────────────────────────────
        if (_containsAny(words, _sosKeywords)) {
          await _triggerSos();
        } else if (_containsAny(words, _detailKeywords)) {
          HapticFeedback.mediumImpact();
          if (lastMedicationAnnouncement != null) {
            await TtsService.instance.speak(lastMedicationAnnouncement!);
          } else {
            await TtsService.instance.speak(
              'No medication scanned yet. Point the camera at a label and tap Start Scan.',
            );
          }
          onDetails?.call();
        } else if (_containsAny(words, _scanKeywords)) {
          HapticFeedback.heavyImpact();
          await TtsService.instance.speak('Starting scan.');
          onScan();
        } else if (_containsAny(words, _stopKeywords)) {
          HapticFeedback.heavyImpact();
          await TtsService.instance.speak('Scan stopped.');
          onStop();
        } else if (_containsAny(words, _commandKeywords)) {
          await TtsService.instance.speak(_helpMessage);
        } else {
          // Unrecognised — repeat what we heard and give help hint
          await TtsService.instance.speak(
            'Heard: "$words". '
            'Say "scan" to start, "details" for last result, or "SOS" for emergency.',
          );
          HapticFeedback.vibrate();
        }
      },
    );

    // If the engine failed to start, reset state and alert the user.
    if (!started) {
      _listening = false;
      await _noSpeechFallback();
    }
  }

  /// Cancels any active listen session.
  Future<void> stopListening() async {
    _listening = false;
    await _stt.stop();
  }

  /// Single-utterance dictation session — used by form mic buttons.
  ///
  /// Fires [onResult] with the recognised text when the user stops speaking.
  /// Fires [onTimeout] after 8 s if no speech is detected.
  Future<void> listenDictation({
    required void Function(String text) onResult,
    required void Function() onTimeout,
    String localeId = 'en_US',
  }) async {
    if (!_initialised) {
      onTimeout();
      return;
    }
    if (_stt.isListening) await _stt.stop();

    bool finished = false;

    await _stt.listen(
      listenOptions: SpeechListenOptions(
        localeId: localeId,
        onDevice: true,
        listenMode: ListenMode.dictation,
        pauseFor: const Duration(seconds: 5),
      ),
      onResult: (r) {
        if (!r.finalResult || finished) return;
        finished = true;
        onResult(r.recognizedWords);
      },
    );

    // Auto-timeout fallback.
    Future.delayed(const Duration(seconds: 8), () {
      if (!finished) {
        finished = true;
        _stt.stop();
        onTimeout();
      }
    });
  }

  // ── Legacy continuous wake-word listener (used during initState) ──────────

  /// Starts continuous background wake-word detection.
  /// Saying [wakeWord] triggers [onWakeWord].
  Future<void> startListening({
    required void Function() onWakeWord,
    String localeId = 'en_US',
  }) async {
    if (!_initialised || _listening) return;
    _listening = true;
    _listenLoop(onWakeWord: onWakeWord, localeId: localeId);
  }

  Future<void> _listenLoop({
    required void Function() onWakeWord,
    required String localeId,
  }) async {
    while (_listening) {
      if (_stt.isListening) {
        await Future.delayed(const Duration(milliseconds: 200));
        continue;
      }
      await _stt.listen(
        listenOptions: SpeechListenOptions(
          localeId: localeId,
          onDevice: true,
          listenMode: ListenMode.dictation,
          pauseFor: const Duration(seconds: 3),
        ),
        onResult: (result) {
          if (!_listening) return;
          if (result.recognizedWords.toLowerCase().contains(wakeWord)) {
            onWakeWord();
          }
        },
      );
      await Future.delayed(const Duration(milliseconds: 300));
    }
  }

  // ── SOS intent ────────────────────────────────────────────────────────────

  /// Reads caretaker phone from Hive and initiates an immediate call.
  Future<void> _triggerSos() async {
    HapticFeedback.heavyImpact();
    final phone = HiveService.instance.caretakerPhone;
    final name  = HiveService.instance.caretakerName ?? 'your caretaker';

    if (phone == null || phone.trim().isEmpty) {
      await TtsService.instance.speak(
        'No emergency contact saved. Please add one in onboarding or settings.',
      );
      return;
    }

    await TtsService.instance.speak('Calling $name now. Emergency contact.');
    HapticFeedback.heavyImpact();

    final uri = Uri(scheme: 'tel', path: phone.trim());
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri);
    } else {
      await TtsService.instance.speak(
        'Unable to make a phone call from this device.',
      );
    }
  }

  // ── Helpers ───────────────────────────────────────────────────────────────

  bool _containsAny(String text, List<String> keywords) =>
      keywords.any((kw) => text.contains(kw));

  Future<void> _noSpeechFallback() async {
    HapticFeedback.vibrate();
    await TtsService.instance.speak(
      "Sorry, I didn't catch that. "
      'Tap the microphone and say "scan", "details", or "SOS".',
    );
  }
}
