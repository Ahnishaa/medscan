import 'package:camera/camera.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:vibration/vibration.dart';
import '../constants/app_constants.dart';
import '../utils/string_matcher.dart';
import 'hive_service.dart';
import 'tts_service.dart';
import 'voice_service.dart';
import '../../shared/models/medication.dart';

// ── State model ──────────────────────────────────────────────────────────────

/// Represents the current state of the OCR scanning pipeline.
class ScannerState {
  /// Raw OCR text extracted from the latest processed frame.
  final String extractedText;

  /// Whether the image stream is actively running.
  final bool isScanning;

  /// True while a frame is in-flight through ML Kit.
  final bool isProcessingFrame;

  /// Non-null when a camera or processing error occurs.
  final String? errorMessage;

  /// Holds the live CameraController after initialisation.
  final CameraController? cameraController;

  /// The best fuzzy match found for the current [extractedText].
  /// Null when no high-confidence match is found.
  final MedicationMatch? currentMatch;

  /// True for a short window after a successful match, to show haptic/audio
  /// confirmation animation in the UI.
  final bool matchJustFound;

  const ScannerState({
    this.extractedText = '',
    this.isScanning = false,
    this.isProcessingFrame = false,
    this.errorMessage,
    this.cameraController,
    this.currentMatch,
    this.matchJustFound = false,
  });

  ScannerState copyWith({
    String? extractedText,
    bool? isScanning,
    bool? isProcessingFrame,
    String? errorMessage,
    CameraController? cameraController,
    MedicationMatch? currentMatch,
    bool? matchJustFound,
    bool clearError = false,
    bool clearCamera = false,
    bool clearMatch = false,
  }) {
    return ScannerState(
      extractedText: extractedText ?? this.extractedText,
      isScanning: isScanning ?? this.isScanning,
      isProcessingFrame: isProcessingFrame ?? this.isProcessingFrame,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      cameraController:
          clearCamera ? null : (cameraController ?? this.cameraController),
      currentMatch: clearMatch ? null : (currentMatch ?? this.currentMatch),
      matchJustFound: matchJustFound ?? this.matchJustFound,
    );
  }

  bool get hasCameraReady =>
      cameraController != null && cameraController!.value.isInitialized;
  bool get hasText => extractedText.trim().isNotEmpty;
  bool get hasError => errorMessage != null;
  bool get hasMatch => currentMatch != null;
}

// ── Controller ───────────────────────────────────────────────────────────────

/// Controls the full OCR → match → TTS/haptic feedback pipeline.
///
/// Architecture:
/// • **Frame lock + time throttle**: prevents concurrent ML Kit calls and
///   caps processing at ~2 fps regardless of camera speed.
/// • **Fuzzy match engine**: after each successful OCR extraction, the raw
///   text is passed through [findBestMatchEnhanced] against the local Hive
///   medication database. 100% on-device — no API calls.
/// • **Deduplication guard**: the same matched medication is not re-announced
///   on consecutive frames — only a new match (or no-match → match transition)
///   triggers TTS + vibration.
/// • **Medication DB lazy-load**: medications are fetched from Hive once on
///   first use and cached in memory for the lifetime of this controller.
class OCRScannerController extends StateNotifier<ScannerState> {
  OCRScannerController() : super(const ScannerState());

  CameraController? _cameraController;
  late final TextRecognizer _textRecognizer;

  /// In-memory cache of the full MOH medication list (loaded once from Hive).
  List<Medication>? _medicationCache;

  /// Frame lock: ensures only one frame is in-flight at a time.
  bool _isProcessingFrame = false;

  /// Timestamp of the last processed frame — used for throttling.
  DateTime _lastProcessedAt = DateTime.fromMillisecondsSinceEpoch(0);

  /// The ID of the last medication that was announced via TTS.
  /// Prevents repeating the same announcement on every frame.
  String? _lastAnnouncedMedicationId;

  /// Prevents concurrent TTS + haptic feedback triggers.
  bool _isFeedbackActive = false;

  // ── Lifecycle ────────────────────────────────────────────────────────────────

  /// Initialises the camera and ML Kit text recogniser.
  /// Must be called after [WidgetsFlutterBinding.ensureInitialized].
  Future<void> initialise(List<CameraDescription> cameras) async {
    if (cameras.isEmpty) {
      state = state.copyWith(
          errorMessage: 'No cameras found on this device.');
      return;
    }

    // Initialise ML Kit text recogniser (Latin script, on-device model).
    _textRecognizer = TextRecognizer(script: TextRecognitionScript.latin);

    // Pre-load the medication database into memory now so the first frame
    // match doesn't stall.
    _medicationCache = HiveService.instance.getAllMedications();

    // Use the first back-facing camera.
    final backCamera = cameras.firstWhere(
      (c) => c.lensDirection == CameraLensDirection.back,
      orElse: () => cameras.first,
    );

    _cameraController = CameraController(
      backCamera,
      ResolutionPreset.high,
      enableAudio: false,
    );

    try {
      await _cameraController!.initialize();
      state = state.copyWith(
          cameraController: _cameraController, clearError: true);
    } on CameraException catch (e) {
      state = state.copyWith(
          errorMessage: 'Camera initialisation failed: ${e.description}');
      return;
    }

    // Auto-focus continuously for sharp label capture.
    try {
      await _cameraController!.setFocusMode(FocusMode.auto);
    } catch (_) {
      // Not all devices support this — non-fatal.
    }
  }

  // ── Scanning control ──────────────────────────────────────────────────────────

  /// Starts the continuous image stream and OCR pipeline.
  Future<void> startScanning() async {
    if (_cameraController == null ||
        !_cameraController!.value.isInitialized) {
      state = state.copyWith(
          errorMessage: 'Camera not initialised. Call initialise() first.');
      return;
    }
    if (state.isScanning) return;

    state = state.copyWith(isScanning: true, clearError: true);
    _cameraController!.startImageStream(_processImageFrame);
  }

  /// Stops the image stream and OCR processing.
  Future<void> stopScanning() async {
    if (!state.isScanning) return;
    try {
      await _cameraController?.stopImageStream();
    } catch (_) {}
    state = state.copyWith(isScanning: false, isProcessingFrame: false);
  }

  /// Clears the current extracted text, match result, and resets the
  /// "last announced" guard so the next match will trigger TTS again.
  void clearResult() {
    _lastAnnouncedMedicationId = null;
    state = state.copyWith(
        extractedText: '', clearMatch: true, matchJustFound: false);
  }

  // ── Frame processing pipeline ────────────────────────────────────────────────

  /// Called for every camera stream frame.
  /// Implements dual-guard: frame lock + 500ms time throttle.
  void _processImageFrame(CameraImage image) {
    // Guard 1: frame lock
    if (_isProcessingFrame) return;

    // Guard 2: time throttle
    final now = DateTime.now();
    if (now.difference(_lastProcessedAt).inMilliseconds <
        AppConstants.ocrFrameThrottleMs) {
      return;
    }

    _isProcessingFrame = true;
    _lastProcessedAt = now;
    state = state.copyWith(isProcessingFrame: true);

    _runOcrAndMatch(image).whenComplete(() {
      _isProcessingFrame = false;
      state = state.copyWith(isProcessingFrame: false);
    });
  }

  /// Runs ML Kit OCR on a camera frame, then fuzzy-matches against the
  /// local medication database, then triggers TTS + haptic feedback.
  Future<void> _runOcrAndMatch(CameraImage image) async {
    // ── Step 1: Build InputImage ─────────────────────────────────────────────
    final InputImage inputImage;
    try {
      inputImage = _buildInputImage(image);
    } catch (_) {
      return; // Skip unreadable frames silently.
    }

    // ── Step 2: OCR ──────────────────────────────────────────────────────────
    String rawText = '';
    try {
      final recognised = await _textRecognizer.processImage(inputImage);
      rawText = recognised.text.trim();
    } catch (e) {
      _debugPrintThrottle('OCR frame error: $e');
      return;
    }

    if (rawText.isEmpty) return;

    // Update the raw OCR text in state immediately.
    state = state.copyWith(extractedText: rawText);

    // ── Step 3: Fuzzy match ──────────────────────────────────────────────────
    final db = _medicationCache;
    if (db == null || db.isEmpty) return;

    final match = findBestMatchEnhanced(rawText, db);

    if (match == null) {
      // No confident match — clear any stale match result.
      if (state.hasMatch) {
        state = state.copyWith(clearMatch: true, matchJustFound: false);
      }
      return;
    }

    // ── Step 4: Deduplication guard ──────────────────────────────────────────
    // Only trigger TTS + haptic if this is a *new* match (different from last).
    final isNewMatch = match.medication.id != _lastAnnouncedMedicationId;

    state = state.copyWith(
      currentMatch: match,
      matchJustFound: isNewMatch,
    );

    if (isNewMatch && !_isFeedbackActive) {
      _lastAnnouncedMedicationId = match.medication.id;

      // Store the announcement for the VUI chatbot "details" intent.
      VoiceService.instance.lastMedicationAnnouncement =
          match.medication.toTtsAnnouncement();

      // Stop the camera sweep — the user found what they need.
      stopScanning();

      // Save the scan record to history.
      _persistScanRecord(rawText, match.medication);

      // Fire TTS + haptic on the next microtask to avoid blocking the frame.
      Future.microtask(() => _triggerFeedback(match.medication));
    }
  }

  // ── Feedback ─────────────────────────────────────────────────────────────────

  /// Triggers vibration haptic + TTS announcement for a confirmed match.
  Future<void> _triggerFeedback(Medication medication) async {
    _isFeedbackActive = true;

    try {
      // Immediate heavy haptic — strong physical confirmation.
      HapticFeedback.heavyImpact();

      // Short confirmation buzz first (50ms) — immediate tactile feedback.
      final canVibrate = (await Vibration.hasVibrator()) == true;
      if (canVibrate) {
        await Vibration.vibrate(duration: 50);
      }

      // Speak the full medication announcement.
      await TtsService.instance.speak(medication.toTtsAnnouncement());

      // Long confirmation buzz after speech (100ms) — signals "done".
      if (canVibrate) {
        await Vibration.vibrate(duration: 100);
      }
    } finally {
      _isFeedbackActive = false;
    }
  }

  // ── Scan history persistence ──────────────────────────────────────────────────

  void _persistScanRecord(String rawText, Medication medication) {
    try {
      final uuid = '${DateTime.now().millisecondsSinceEpoch}';
      HiveService.instance.saveScanRecord(uuid, {
        'id': uuid,
        'rawText': rawText,
        'matchedMedicationId': medication.id,
        'matchedMedicationName': medication.name,
        'scannedAt': DateTime.now().toIso8601String(),
        'wasSuccessful': true,
      });
    } catch (_) {
      // History persistence failure is non-fatal.
    }
  }

  // ── InputImage construction ───────────────────────────────────────────────────

  InputImage _buildInputImage(CameraImage image) {
    final allBytes = WriteBuffer();
    for (final plane in image.planes) {
      allBytes.putUint8List(plane.bytes);
    }
    final bytes = allBytes.done().buffer.asUint8List();

    final imageSize = Size(
      image.width.toDouble(),
      image.height.toDouble(),
    );

    final imageRotation = _resolveRotation(
      _cameraController!.description.sensorOrientation,
    );

    final inputImageFormat =
        InputImageFormatValue.fromRawValue(image.format.raw) ??
            InputImageFormat.nv21;

    return InputImage.fromBytes(
      bytes: bytes,
      metadata: InputImageMetadata(
        size: imageSize,
        rotation: imageRotation,
        format: inputImageFormat,
        bytesPerRow: image.planes.first.bytesPerRow,
      ),
    );
  }

  InputImageRotation _resolveRotation(int sensorOrientation) {
    switch (sensorOrientation) {
      case 90:
        return InputImageRotation.rotation90deg;
      case 180:
        return InputImageRotation.rotation180deg;
      case 270:
        return InputImageRotation.rotation270deg;
      default:
        return InputImageRotation.rotation0deg;
    }
  }

  // ── Disposal ──────────────────────────────────────────────────────────────────

  @override
  Future<void> dispose() async {
    await stopScanning();
    await TtsService.instance.stop();
    await _textRecognizer.close();
    await _cameraController?.dispose();
    _cameraController = null;
    _medicationCache = null;
    super.dispose();
  }
}

// ── Riverpod providers ────────────────────────────────────────────────────────

/// Global provider for the full OCR scanner controller + state.
final ocrScannerProvider =
    StateNotifierProvider<OCRScannerController, ScannerState>(
  (ref) => OCRScannerController(),
);

/// Convenience provider — just the raw OCR text string.
final extractedTextProvider = Provider<String>(
  (ref) => ref.watch(ocrScannerProvider).extractedText,
);

/// Convenience provider — just the current medication match (or null).
final currentMatchProvider = Provider<MedicationMatch?>(
  (ref) => ref.watch(ocrScannerProvider).currentMatch,
);

// ── Debug helper ──────────────────────────────────────────────────────────────

DateTime _lastDebugPrint = DateTime.fromMillisecondsSinceEpoch(0);

void _debugPrintThrottle(String msg, {int throttleMs = 2000}) {
  final now = DateTime.now();
  if (now.difference(_lastDebugPrint).inMilliseconds > throttleMs) {
    _lastDebugPrint = now;
    // ignore: avoid_print
    print('[MedScan OCR] $msg');
  }
}
