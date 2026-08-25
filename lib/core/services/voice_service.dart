import 'dart:async';
import 'package:flutter/services.dart';
import 'package:speech_to_text/speech_to_text.dart';
import 'package:url_launcher/url_launcher.dart';
import 'hive_service.dart';
import 'tts_service.dart';

/// Conversational voice command service for MedScan.
///
/// Provides **continuous wake-word detection** and **push-to-talk** voice
/// control. The app constantly listens in the background for the trigger word
/// "MedScan". When detected, it responds with a TTS chime ("Yes?") and a
/// heavy haptic, then actively listens for the user's next command.
///
/// Supported intents
/// -----------------
/// | Keywords                              | Intent               |
/// |---------------------------------------|----------------------|
/// | "scan", "start", "read"               | [onScan]             |
/// | "stop", "pause"                       | [onStop]             |
/// | "help", "sos", "emergency"            | → SOS call           |
/// | "what is this", "details", "info"     | → [onDetails]        |
/// | "what is my medicine", "read          | → chatbot read-back  |
/// |  instructions", "medicine"            |                      |
/// | "commands", "what can you do"         | → TTS command list   |
/// | "finish", "close", "done"             | → [onFinish]         |
///
/// Audio + haptic feedback
/// -----------------------
/// • Wake word detected → TTS "Yes?" + `heavyImpact`
/// • Listening start    → TTS "Listening" + `heavyImpact`
/// • Listening stop     → `selectionClick`
/// • Command matched    → `heavyImpact` + intent-specific TTS
/// • No speech / fail   → TTS "Sorry, I didn't catch that." + `vibrate`
///
/// All speech recognition is 100 % on-device (`onDevice: true`).
class VoiceService {
  VoiceService._();
  static final VoiceService instance = VoiceService._();

  final SpeechToText _stt = SpeechToText();

  bool _initialised = false;
  bool _listening    = false;

  /// Whether the continuous wake-word loop is actively running.
  bool _wakeWordActive = false;

  bool get isListening => _listening;
  bool get isWakeWordActive => _wakeWordActive;

  // ── Wake-word ─────────────────────────────────────────────────────────────
  static const String wakeWord = 'medscan';

  // ── Intents ───────────────────────────────────────────────────────────────

  static const _scanKeywords    = ['scan', 'start', 'read', 'begin', 'go'];
  static const _stopKeywords    = ['stop', 'pause', 'cancel', 'end'];
  static const _sosKeywords     = ['help', 'sos', 'emergency', 'call'];
  static const _detailKeywords  = ['what is this', 'details', 'info',
                                    'what medication', 'tell me', 'describe'];
  static const _chatbotKeywords = ['what is my medicine', 'read instructions',
                                    'medicine', 'medication details',
                                    'read label', 'what did you scan',
                                    'what did it say'];
  static const _commandKeywords = ['commands', 'what can you do',
                                    'what do you do', 'assist'];
  static const _finishKeywords  = ['finish', 'close', 'done', 'exit', 'bye'];

  static const _helpMessage =
      'Available commands: '
      'Say "scan" or "start" to begin scanning a medication label. '
      'Say "stop" or "pause" to stop scanning. '
      'Say "details" or "what is this" to hear the last medication found. '
      'Say "what is my medicine" or "read instructions" for a full read-back. '
      'Say "SOS" or "emergency" to call your caretaker. '
      'Say "help" to hear this message again.';

  /// Holds the last matched medication announcement for the "details" /
  /// chatbot intent.
  String? lastMedicationAnnouncement;

  // ── Lifecycle ─────────────────────────────────────────────────────────────

  /// Initialises the STT engine. Must be called once before any listen method.
  /// Returns `false` if the device has no speech recognition or mic permission
  /// was denied.
  Future<bool> init() async {
    if (_initialised) return true;
    try {
      _initialised = await _stt.initialize(
        onError: (error) {
          // Non-fatal — each session handles its own errors.
          // ignore: avoid_print
          print('[VoiceService] STT error: ${error.errorMsg}');
        },
        debugLogging: false,
      );
    } catch (e) {
      _initialised = false;
    }
    return _initialised;
  }

  // ── Continuous wake-word detection ────────────────────────────────────────

  /// Starts a **continuous background listening loop** for the wake word
  /// "MedScan".
  ///
  /// When the wake word is detected:
  ///   1. Heavy haptic + TTS chime ("Yes?")
  ///   2. Actively listens for the user's next command
  ///   3. Dispatches the matching intent via [onScan], [onStop], etc.
  ///   4. Resumes the background wake-word loop
  ///
  /// [onScan]    — fires on "scan / start / read"
  /// [onStop]    — fires on "stop / pause"
  /// [onDetails] — fires on "details / what is this"
  /// [onFinish]  — fires on "finish / close / done"
  Future<void> startContinuousListening({
    required VoidCallback onScan,
    required VoidCallback onStop,
    VoidCallback? onDetails,
    VoidCallback? onFinish,
    String localeId = 'en_US',
  }) async {
    if (!_initialised) return;
    if (_wakeWordActive) return; // already running

    _wakeWordActive = true;
    _wakeWordLoop(
      onScan: onScan,
      onStop: onStop,
      onDetails: onDetails,
      onFinish: onFinish,
      localeId: localeId,
    );
  }

  /// Stops the continuous wake-word loop.
  Future<void> stopContinuousListening() async {
    _wakeWordActive = false;
    _listening = false;
    if (_stt.isListening) await _stt.stop();
  }

  /// Internal loop: listens for wake word, handles chime, then listens for
  /// the command, then loops again.
  Future<void> _wakeWordLoop({
    required VoidCallback onScan,
    required VoidCallback onStop,
    VoidCallback? onDetails,
    VoidCallback? onFinish,
    required String localeId,
  }) async {
    while (_wakeWordActive) {
      // If STT is already busy (e.g. from a previous cycle), wait briefly.
      if (_stt.isListening) {
        await Future.delayed(const Duration(milliseconds: 200));
        continue;
      }

      final Completer<String?> completer = Completer<String?>();

      try {
        await _stt.listen(
          listenOptions: SpeechListenOptions(
            localeId: localeId,
            onDevice: true,
            listenMode: ListenMode.dictation,
            pauseFor: const Duration(seconds: 3),
          ),
          onResult: (result) {
            if (!_wakeWordActive) return;
            final words = result.recognizedWords.toLowerCase().trim();
            if (words.isNotEmpty && !completer.isCompleted) {
              completer.complete(words);
            }
          },
        );
      } catch (_) {
        // STT start failure — wait and retry.
        if (!completer.isCompleted) completer.complete(null);
      }

      // Timeout: if no speech after 4s, the completer gets null.
      Future.delayed(const Duration(seconds: 4), () {
        if (!completer.isCompleted) completer.complete(null);
      });

      final heardWords = await completer.future;
      if (_stt.isListening) await _stt.stop();
      if (!_wakeWordActive) break;

      // Check for wake word in the heard phrase.
      if (heardWords != null && heardWords.contains(wakeWord)) {
        // ── Wake word detected! ──────────────────────────────────────────
        HapticFeedback.heavyImpact();
        await TtsService.instance.speak('Yes?');

        // Check if the wake word came with an inline command
        // (e.g. "MedScan, start scanning")
        final afterWake = heardWords.substring(
          heardWords.indexOf(wakeWord) + wakeWord.length,
        ).trim();

        String commandWords;
        if (afterWake.length > 2) {
          // There was an inline command after the wake word.
          commandWords = afterWake;
        } else {
          // No inline command — actively listen for the next utterance.
          commandWords = await _listenForCommand(localeId: localeId) ?? '';
        }

        if (!_wakeWordActive) break;

        // ── Dispatch intent ──────────────────────────────────────────────
        await _dispatchIntent(
          words: commandWords,
          onScan: onScan,
          onStop: onStop,
          onDetails: onDetails,
          onFinish: onFinish,
        );
      }

      // Brief pause before restarting the loop.
      if (_wakeWordActive) {
        await Future.delayed(const Duration(milliseconds: 300));
      }
    }
  }

  /// Listens for a single command utterance after the wake word chime.
  Future<String?> _listenForCommand({String localeId = 'en_US'}) async {
    _listening = true;
    HapticFeedback.heavyImpact();

    final Completer<String?> completer = Completer<String?>();

    try {
      await _stt.listen(
        listenOptions: SpeechListenOptions(
          localeId: localeId,
          onDevice: true,
          listenMode: ListenMode.confirmation,
          pauseFor: const Duration(seconds: 5),
        ),
        onResult: (result) {
          if (!result.finalResult) return;
          final words = result.recognizedWords.toLowerCase().trim();
          if (!completer.isCompleted) {
            completer.complete(words);
          }
        },
      );
    } catch (_) {
      if (!completer.isCompleted) completer.complete(null);
    }

    // Timeout fallback.
    Future.delayed(const Duration(seconds: 7), () {
      if (!completer.isCompleted) completer.complete(null);
    });

    final result = await completer.future;
    _listening = false;
    HapticFeedback.selectionClick();
    return result;
  }

  /// Routes a recognised command string to the matching intent handler.
  Future<void> _dispatchIntent({
    required String words,
    required VoidCallback onScan,
    required VoidCallback onStop,
    VoidCallback? onDetails,
    VoidCallback? onFinish,
  }) async {
    if (words.isEmpty) {
      await _noSpeechFallback();
      return;
    }

    // ── Intent matching (order matters — most specific first) ────────────
    if (_containsAny(words, _sosKeywords)) {
      await _triggerSos();
    } else if (_containsAny(words, _chatbotKeywords)) {
      // Chatbot intent: full read-back of last medication
      HapticFeedback.mediumImpact();
      if (lastMedicationAnnouncement != null) {
        await TtsService.instance.speak(lastMedicationAnnouncement!);
      } else {
        await TtsService.instance.speak(
          'No medication has been scanned yet. '
          'Say "MedScan, start scanning" to scan a label.',
        );
      }
      onDetails?.call();
    } else if (_containsAny(words, _detailKeywords)) {
      HapticFeedback.mediumImpact();
      if (lastMedicationAnnouncement != null) {
        await TtsService.instance.speak(lastMedicationAnnouncement!);
      } else {
        await TtsService.instance.speak(
          'No medication scanned yet. Point the camera at a label and '
          'say "MedScan, start scanning".',
        );
      }
      onDetails?.call();
    } else if (_containsAny(words, _finishKeywords)) {
      HapticFeedback.heavyImpact();
      await TtsService.instance.speak('Goodbye.');
      onFinish?.call();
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
      // Unrecognised — repeat what we heard and give help hint.
      await TtsService.instance.speak(
        'Heard: "$words". '
        'Say "scan" to start, "details" for last result, or "SOS" for emergency.',
      );
      HapticFeedback.vibrate();
    }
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

    // Auditory + haptic: listening begins.
    HapticFeedback.heavyImpact();
    await TtsService.instance.speak('Listening.');

    // Use a Completer so this method properly awaits the async onResult
    // callback instead of returning before the result fires.
    final Completer<String?> completer = Completer<String?>();

    bool started = false;
    try {
      started = await _stt.listen(
        listenOptions: SpeechListenOptions(
          localeId: localeId,
          onDevice: true,
          listenMode: ListenMode.confirmation,
          pauseFor: const Duration(seconds: 5),
        ),
        onResult: (result) {
          if (!result.finalResult) return; // wait for final transcript
          final words = result.recognizedWords.toLowerCase().trim();
          if (!completer.isCompleted) completer.complete(words);
        },
      );
    } catch (_) {
      if (!completer.isCompleted) completer.complete(null);
    }

    if (!started) {
      _listening = false;
      if (!completer.isCompleted) completer.complete(null);
    }

    // Timeout fallback: resolve after 8 s if the engine never fires.
    Future.delayed(const Duration(seconds: 8), () {
      if (!completer.isCompleted) completer.complete(null);
    });

    final words = await completer.future;
    if (_stt.isListening) await _stt.stop();
    _listening = false;
    HapticFeedback.selectionClick(); // listening stopped haptic

    if (words == null || words.isEmpty) {
      await _noSpeechFallback();
      return;
    }

    // ── Intent matching ──────────────────────────────────────────────────
    await _dispatchIntent(
      words: words,
      onScan: onScan,
      onStop: onStop,
      onDetails: onDetails,
    );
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

    // Use a Completer so this method properly waits for the async speech
    // result before returning to the caller.
    final Completer<String?> completer = Completer<String?>();

    try {
      final started = await _stt.listen(
        listenOptions: SpeechListenOptions(
          localeId: localeId,
          onDevice: true,
          listenMode: ListenMode.dictation,
          pauseFor: const Duration(seconds: 5),
        ),
        onResult: (r) {
          if (!r.finalResult) return;
          final text = r.recognizedWords.trim();
          if (!completer.isCompleted) completer.complete(text);
        },
      );

      if (!started) {
        if (!completer.isCompleted) completer.complete(null);
      }
    } catch (_) {
      if (!completer.isCompleted) completer.complete(null);
    }

    // Auto-timeout fallback after 8 s.
    Future.delayed(const Duration(seconds: 8), () {
      if (!completer.isCompleted) completer.complete(null);
    });

    final result = await completer.future;
    if (_stt.isListening) await _stt.stop();

    if (result != null && result.isNotEmpty) {
      onResult(result);
    } else {
      onTimeout();
    }
  }

  // ── Auto-dictation (hands-free: TTS prompt → auto-listen) ────────────────

  /// Speaks [prompt] via TTS, then **automatically** opens the listening stream
  /// to capture the user's spoken answer — no mic-tap required.
  ///
  /// Used during onboarding so the VUI asks a question and immediately listens
  /// for the answer.
  ///
  /// [onResult]  — fires with the recognised text.
  /// [onTimeout] — fires if no speech is detected within the timeout window.
  Future<void> autoDictate({
    required String prompt,
    required void Function(String text) onResult,
    required void Function() onTimeout,
    String localeId = 'en_US',
  }) async {
    // Speak the prompt first.
    await TtsService.instance.speak(prompt);

    // Brief pause so the mic doesn't pick up TTS echo.
    await Future.delayed(const Duration(milliseconds: 400));

    // Now listen.
    await listenDictation(
      onResult: onResult,
      onTimeout: onTimeout,
      localeId: localeId,
    );
  }

  // ── Audio Guidebook ──────────────────────────────────────────────────────

  /// Plays the mandatory post-setup Audio Guidebook.
  ///
  /// Reads the full guide via TTS. Then starts a mini wake-word loop that
  /// only responds to "MedScan, finish" to close the guide.
  ///
  /// [onComplete] is called when the user says "finish" to close the guide,
  /// or after the guide text completes if no interaction occurs.
  Future<void> playAudioGuidebook({
    required VoidCallback onComplete,
  }) async {
    const guidebookText =
        'Setup complete. Welcome to your audio guidebook. '
        'To use this app completely hands-free, just say the word '
        '"MedScan" at any time. '
        'You can say "MedScan, start scanning", or '
        '"MedScan, call for help". '
        'Say "MedScan, finish" to close this guide.';

    HapticFeedback.heavyImpact();
    await TtsService.instance.speak(guidebookText);

    // After reading the guide, wait for the user to say "MedScan, finish".
    // Time out after 30 seconds if no response.
    bool guideClosed = false;
    final ok = await init();
    if (!ok) {
      onComplete();
      return;
    }

    // Brief mini-loop: listen for "finish" command via wake word.
    for (int attempt = 0; attempt < 3 && !guideClosed; attempt++) {
      if (_stt.isListening) await _stt.stop();

      final Completer<String?> completer = Completer<String?>();

      try {
        await _stt.listen(
          listenOptions: SpeechListenOptions(
            onDevice: true,
            listenMode: ListenMode.dictation,
            pauseFor: const Duration(seconds: 5),
          ),
          onResult: (result) {
            final words = result.recognizedWords.toLowerCase().trim();
            if (words.isNotEmpty && !completer.isCompleted) {
              completer.complete(words);
            }
          },
        );
      } catch (_) {
        if (!completer.isCompleted) completer.complete(null);
      }

      Future.delayed(const Duration(seconds: 10), () {
        if (!completer.isCompleted) completer.complete(null);
      });

      final heard = await completer.future;
      if (_stt.isListening) await _stt.stop();

      if (heard != null && _containsAny(heard, _finishKeywords)) {
        guideClosed = true;
        HapticFeedback.heavyImpact();
        await TtsService.instance.speak(
          'Guidebook closed. You are ready to use MedScan.',
        );
      }
    }

    onComplete();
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
      'Say "MedScan" followed by your command, for example: '
      '"MedScan, scan" or "MedScan, help".',
    );
  }
}
