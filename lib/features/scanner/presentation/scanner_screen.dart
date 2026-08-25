import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/services/ocr_service.dart';
import '../../../core/services/tts_service.dart';
import '../../../core/services/voice_service.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/ocr_text_overlay.dart';
import '../../../shared/widgets/medication_match_card.dart';
import '../../history/presentation/dashboard_screen.dart';

/// The primary MedScan screen — live camera feed with OCR overlay and
/// medication match results. Fully accessible with TTS + haptic feedback.
class ScannerScreen extends ConsumerStatefulWidget {
  const ScannerScreen({super.key});

  @override
  ConsumerState<ScannerScreen> createState() => _ScannerScreenState();
}

class _ScannerScreenState extends ConsumerState<ScannerScreen>
    with WidgetsBindingObserver {
  bool _isVoiceListening = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initCamera();
    _initVoice();
  }

  Future<void> _initCamera() async {
    final cameras = await availableCameras();
    await ref.read(ocrScannerProvider.notifier).initialise(cameras);
    await ref.read(ocrScannerProvider.notifier).startScanning();
  }

  /// Initialises the continuous wake-word listener.
  /// Saying "MedScan" triggers a TTS chime ("Yes?"), then actively listens
  /// for the user's command and dispatches the matching intent.
  Future<void> _initVoice() async {
    final ok = await VoiceService.instance.init();
    if (!ok || !mounted) return;
    await VoiceService.instance.startContinuousListening(
      onScan: () {
        if (!mounted) return;
        ref.read(ocrScannerProvider.notifier).startScanning();
      },
      onStop: () {
        if (!mounted) return;
        ref.read(ocrScannerProvider.notifier).stopScanning();
      },
      onDetails: () {
        // The TTS is already spoken inside VoiceService; no UI action needed.
      },
    );
  }

  /// Push-to-talk: invoked when the user taps the microphone button.
  /// Stops the continuous wake-word loop temporarily, runs a single-utterance
  /// command listen session, then re-enables background listening.
  Future<void> _onMicTap() async {
    if (_isVoiceListening) return; // already in a session
    if (!mounted) return;
    setState(() => _isVoiceListening = true);

    // Stop continuous loop so it doesn't compete with the command session.
    await VoiceService.instance.stopContinuousListening();

    await VoiceService.instance.startCommandListen(
      onScan: () {
        if (!mounted) return;
        ref.read(ocrScannerProvider.notifier).startScanning();
      },
      onStop: () {
        if (!mounted) return;
        ref.read(ocrScannerProvider.notifier).stopScanning();
      },
      onDetails: () {
        // The TTS is already spoken inside VoiceService; no UI action needed.
      },
    );

    if (mounted) setState(() => _isVoiceListening = false);

    // Restart continuous wake-word listener.
    await _initVoice();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState appState) {
    final controller = ref.read(ocrScannerProvider.notifier);
    final scannerState = ref.read(ocrScannerProvider);
    if (!scannerState.hasCameraReady) return;

    if (appState == AppLifecycleState.inactive ||
        appState == AppLifecycleState.paused) {
      controller.stopScanning();
    } else if (appState == AppLifecycleState.resumed) {
      controller.startScanning();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    VoiceService.instance.stopContinuousListening();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(ocrScannerProvider);

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          // ── Camera preview ─────────────────────────────────────────────────────
          // Guard: only build _CameraLayer once the controller is fully
          // initialised (value.isInitialized) to prevent LateInitializationError
          // and the blank-frame crash on first render.
          if (state.hasCameraReady &&
              state.cameraController!.value.isInitialized)
            _CameraLayer(controller: state.cameraController!)
          else
            _CameraPlaceholder(error: state.errorMessage),

          // ── Dim overlay when a match is shown ──────────────────────────────
          if (state.hasMatch)
            AnimatedOpacity(
              opacity: 0.45,
              duration: const Duration(milliseconds: 400),
              child: Container(color: Colors.black),
            ),

          // Viewfinder removed — was rendering distorted corner overlays.

          // ── Top header ─────────────────────────────────────────────────────
          _TopHeader(
            isScanning: state.isScanning,
            isVoiceListening: _isVoiceListening,
            onMicTap: _onMicTap,
          ),

          // ── Match result card (shown when a medication is found) ────────────
          if (state.hasMatch)
            Positioned(
              top: MediaQuery.of(context).padding.top + 72,
              left: 0,
              right: 0,
              bottom: 120,
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: MedicationMatchCard(
                  match: state.currentMatch!,
                  onDismiss: () =>
                      ref.read(ocrScannerProvider.notifier).clearResult(),
                ),
              ),
            )
          else
            // ── Raw OCR text overlay ─────────────────────────────────────────
            Positioned(
              bottom: 120,
              left: 0,
              right: 0,
              child: OcrTextOverlay(
                text: state.extractedText,
                isProcessing: state.isProcessingFrame,
              ),
            ),

          // ── Bottom control bar ─────────────────────────────────────────────────
          Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // ── Prominent History button (always visible) ───────────────────
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 0),
                  child: Semantics(
                    button: true,
                    label: 'Open scan history',
                    child: GestureDetector(
                      onTap: () {
                        HapticFeedback.selectionClick();
                        TtsService.instance.speak('Opening scan history.');
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => const DashboardScreen(),
                          ),
                        );
                      },
                      child: Container(
                        height: 50,
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.65),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.3),
                            width: 1.5,
                          ),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: const [
                            Icon(Icons.history_rounded,
                                color: Colors.white, size: 20),
                            SizedBox(width: 8),
                            Text(
                              'HISTORY',
                              style: TextStyle(
                                fontFamily: 'Inter',
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                                letterSpacing: 1.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                // ── Mega scan button ────────────────────────────────────────────
                _MegaScanButton(
                  isScanning: state.isScanning,
                  hasMatch: state.hasMatch,
                  onToggleScan: () {
                    HapticFeedback.heavyImpact();
                    if (state.isScanning) {
                      ref.read(ocrScannerProvider.notifier).stopScanning();
                    } else {
                      ref.read(ocrScannerProvider.notifier).startScanning();
                    }
                  },
                  onClear: () {
                    HapticFeedback.heavyImpact();
                    ref.read(ocrScannerProvider.notifier).clearResult();
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ── Sub-widgets ──────────────────────────────────────────────────────────────

class _CameraLayer extends StatelessWidget {
  final CameraController controller;
  const _CameraLayer({required this.controller});

  @override
  Widget build(BuildContext context) {
    // Most Android back cameras have a 90° sensor offset — the raw preview
    // frame is landscape while the device is held portrait. We rotate it so
    // it appears upright, then use a clipped FittedBox so it fills the screen
    // without any letterboxing or pixel stretching.
    final sensor       = controller.description.sensorOrientation;
    final quarterTurns = (sensor ~/ 90) % 4;

    final previewSize   = controller.value.previewSize!;
    final isRotated     = quarterTurns.isOdd;
    final displayWidth  = isRotated ? previewSize.height : previewSize.width;
    final displayHeight = isRotated ? previewSize.width  : previewSize.height;
    final cameraAspectRatio = displayWidth / displayHeight;

    return LayoutBuilder(builder: (context, constraints) {
      final screenWidth  = constraints.maxWidth;
      final screenHeight = constraints.maxHeight;

      // Scale the camera output so it COVERS the screen (like BoxFit.cover),
      // then clip the overflow. This prevents any black bars or stretching.
      final screenAspect = screenWidth / screenHeight;
      final double scale = cameraAspectRatio > screenAspect
          ? screenHeight / (screenWidth / cameraAspectRatio) // height-limited
          : screenWidth  / (screenHeight * cameraAspectRatio); // width-limited

      return ClipRect(
        child: OverflowBox(
          maxWidth:  screenWidth  * scale,
          maxHeight: screenHeight * scale,
          child: AspectRatio(
            aspectRatio: cameraAspectRatio,
            child: RotatedBox(
              quarterTurns: quarterTurns,
              child: CameraPreview(controller),
            ),
          ),
        ),
      );
    });
  }
}



class _CameraPlaceholder extends StatelessWidget {
  final String? error;
  const _CameraPlaceholder({this.error});

  @override
  Widget build(BuildContext context) {
    return Container(
      color: AppTheme.darkBackground,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(color: AppTheme.primaryBlue),
            const SizedBox(height: 20),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 32),
              child: Text(
                error ?? 'Initialising camera…',
                style: AppTheme.bodyMedium,
                textAlign: TextAlign.center,
              ),
            ),
          ],
        ),
      ),
    );
  }
}


class _TopHeader extends StatelessWidget {
  final bool isScanning;
  final bool isVoiceListening;
  final VoidCallback onMicTap;

  const _TopHeader({
    required this.isScanning,
    required this.isVoiceListening,
    required this.onMicTap,
  });

  @override
  Widget build(BuildContext context) {
    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      child: Container(
        padding: EdgeInsets.only(
          top: MediaQuery.of(context).padding.top + 8,
          bottom: 12,
          left: 20,
          right: 12,
        ),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Colors.black.withValues(alpha: 0.80),
              Colors.transparent,
            ],
          ),
        ),
        child: Row(
          children: [
            const Icon(Icons.medication_rounded,
                color: AppTheme.accent, size: 28),
            const SizedBox(width: 10),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('MedScan',
                    style: AppTheme.headlineMedium.copyWith(fontSize: 18)),
                Text(
                  isVoiceListening
                      ? 'Listening…'
                      : isScanning
                          ? 'Scanning…'
                          : 'Paused',
                  style: AppTheme.bodyMedium.copyWith(fontSize: 11),
                ),
              ],
            ),
            const Spacer(),
            // ── History button ─────────────────────────────────────────────
            Semantics(
              button: true,
              label: 'Open scan history',
              child: GestureDetector(
                onTap: () {
                  TtsService.instance.speak('Opening scan history.');
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => const DashboardScreen(),
                    ),
                  );
                },
                child: Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.white.withValues(alpha: 0.12),
                    border: Border.all(
                        color: Colors.white.withValues(alpha: 0.4), width: 1.5),
                  ),
                  child: const Icon(Icons.history_rounded,
                      color: Colors.white, size: 22),
                ),
              ),
            ),
            const SizedBox(width: 10),
            // ── Voice mic button ───────────────────────────────────────────
            Semantics(
              button: true,
              label: isVoiceListening
                  ? 'Microphone active. Listening for voice command.'
                  : 'Tap to give a voice command. Say scan, stop, SOS, or details.',
              child: GestureDetector(
                onTap: onMicTap,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 250),
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: isVoiceListening
                        ? AppTheme.danger.withValues(alpha: 0.85)
                        : AppTheme.accent.withValues(alpha: 0.18),
                    border: Border.all(
                      color: isVoiceListening ? AppTheme.danger : AppTheme.accent,
                      width: 2,
                    ),
                    boxShadow: isVoiceListening
                        ? [
                            BoxShadow(
                              color: AppTheme.danger.withValues(alpha: 0.55),
                              blurRadius: 14,
                              spreadRadius: 2,
                            ),
                          ]
                        : [
                            BoxShadow(
                              color: AppTheme.accent.withValues(alpha: 0.30),
                              blurRadius: 8,
                            ),
                          ],
                  ),
                  child: Icon(
                    isVoiceListening
                        ? Icons.mic_rounded
                        : Icons.mic_none_rounded,
                    color: isVoiceListening ? Colors.white : AppTheme.accent,
                    size: 22,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Massive, screen-filling scan button that occupies the bottom ~40% of the
/// screen. Intentionally huge so visually impaired users can tap it easily.
/// Full [Semantics] label provided for screen-reader users.
class _MegaScanButton extends StatelessWidget {
  final bool isScanning;
  final bool hasMatch;
  final VoidCallback onToggleScan;
  final VoidCallback onClear;

  const _MegaScanButton({
    required this.isScanning,
    required this.hasMatch,
    required this.onToggleScan,
    required this.onClear,
  });

  @override
  Widget build(BuildContext context) {
    final screenHeight = MediaQuery.of(context).size.height;
    final buttonHeight = screenHeight * 0.75; // 75 % of screen height
    final bottomPad   = MediaQuery.of(context).padding.bottom;

    final Color btnColor = hasMatch
        ? AppTheme.success
        : isScanning
            ? AppTheme.danger
            : AppTheme.accent;

    final IconData btnIcon = hasMatch
        ? Icons.check_circle_outline_rounded
        : isScanning
            ? Icons.stop_circle_outlined
            : Icons.qr_code_scanner_rounded;

    final String btnLabel = hasMatch
        ? 'Medication identified. Tap to dismiss.'
        : isScanning
            ? 'Scanning active. Tap anywhere in the bottom half to stop.'
            : 'Tap anywhere in the bottom half to start scanning.';

    final String btnText = hasMatch
        ? 'DISMISS'
        : isScanning
            ? 'STOP SCAN'
            : 'START SCAN';

    return Semantics(
      button: true,
      label: btnLabel,
      child: GestureDetector(
        onTap: hasMatch ? onClear : onToggleScan,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 250),
          height: buttonHeight + bottomPad,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Colors.transparent,
                btnColor.withValues(alpha: 0.82),
                btnColor,
              ],
              stops: const [0.0, 0.35, 1.0],
            ),
          ),
          child: Padding(
            padding: EdgeInsets.only(bottom: bottomPad),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                // Pulsing icon
                AnimatedContainer(
                  duration: const Duration(milliseconds: 250),
                  width: 88,
                  height: 88,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.black.withValues(alpha: 0.25),
                    border: Border.all(
                        color: Colors.white.withValues(alpha: 0.6),
                        width: 3),
                  ),
                  child: Icon(btnIcon,
                      color: Colors.white, size: 48),
                ),
                const SizedBox(height: 20),
                Text(
                  btnText,
                  style: const TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 26,
                    fontWeight: FontWeight.w900,
                    color: Colors.white,
                    letterSpacing: 2.5,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  hasMatch
                      ? 'Tap to clear result'
                      : isScanning
                          ? 'Hold camera over medication label'
                          : 'Tap anywhere here to begin',
                  style: const TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 15,
                    color: Colors.white70,
                    fontWeight: FontWeight.w400,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
