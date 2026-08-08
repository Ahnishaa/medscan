import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/services/ocr_service.dart';
import '../../../core/services/voice_service.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/ocr_text_overlay.dart';
import '../../../shared/widgets/medication_match_card.dart';

/// The primary MedScan screen — live camera feed with OCR overlay and
/// medication match results. Fully accessible with TTS + haptic feedback.
class ScannerScreen extends ConsumerStatefulWidget {
  const ScannerScreen({super.key});

  @override
  ConsumerState<ScannerScreen> createState() => _ScannerScreenState();
}

class _ScannerScreenState extends ConsumerState<ScannerScreen>
    with WidgetsBindingObserver {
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

  /// Initialises the offline wake-word listener.
  /// Saying "MedScan" triggers the camera scanner hands-free.
  Future<void> _initVoice() async {
    final ok = await VoiceService.instance.init();
    if (!ok || !mounted) return;
    await VoiceService.instance.startListening(
      onWakeWord: () {
        if (!mounted) return;
        final notifier = ref.read(ocrScannerProvider.notifier);
        notifier.startScanning();
      },
    );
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
    VoiceService.instance.stopListening();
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
          // ── Camera preview ─────────────────────────────────────────────────
          if (state.hasCameraReady)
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

          // ── Viewfinder corners ─────────────────────────────────────────────
          if (!state.hasMatch) const _ScanViewfinder(),

          // ── Top header ─────────────────────────────────────────────────────
          _TopHeader(isScanning: state.isScanning),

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

          // ── Bottom control bar ─────────────────────────────────────────────
          Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            child: _BottomBar(
              isScanning: state.isScanning,
              hasMatch: state.hasMatch,
              onToggleScan: () {
                if (state.isScanning) {
                  ref.read(ocrScannerProvider.notifier).stopScanning();
                } else {
                  ref.read(ocrScannerProvider.notifier).startScanning();
                }
              },
              onClear: () =>
                  ref.read(ocrScannerProvider.notifier).clearResult(),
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
    return ClipRect(
      child: SizedBox.expand(
        child: FittedBox(
          fit: BoxFit.cover,
          child: SizedBox(
            width: controller.value.previewSize!.height,
            height: controller.value.previewSize!.width,
            child: CameraPreview(controller),
          ),
        ),
      ),
    );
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

class _ScanViewfinder extends StatelessWidget {
  const _ScanViewfinder();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: CustomPaint(
        size: const Size(260, 160),
        painter: _CornerPainter(),
      ),
    );
  }
}

class _CornerPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = AppTheme.accent
      ..strokeWidth = 3.5
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    const cl = 28.0;
    const r = 8.0;

    // Top-left
    canvas.drawPath(
        Path()
          ..moveTo(0, cl + r)
          ..arcToPoint(const Offset(r, r), radius: const Radius.circular(r))
          ..lineTo(cl, 0),
        paint);
    // Top-right
    canvas.drawPath(
        Path()
          ..moveTo(size.width - cl, 0)
          ..lineTo(size.width - r, 0)
          ..arcToPoint(Offset(size.width, r), radius: const Radius.circular(r))
          ..lineTo(size.width, cl + r),
        paint);
    // Bottom-left
    canvas.drawPath(
        Path()
          ..moveTo(0, size.height - cl - r)
          ..arcToPoint(Offset(r, size.height - r),
              radius: const Radius.circular(r))
          ..lineTo(cl, size.height),
        paint);
    // Bottom-right
    canvas.drawPath(
        Path()
          ..moveTo(size.width - cl, size.height)
          ..lineTo(size.width - r, size.height)
          ..arcToPoint(Offset(size.width, size.height - r),
              radius: const Radius.circular(r), clockwise: false)
          ..lineTo(size.width, size.height - cl - r),
        paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _TopHeader extends StatelessWidget {
  final bool isScanning;
  const _TopHeader({required this.isScanning});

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
          right: 20,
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
                  isScanning ? 'Scanning…' : 'Paused',
                  style: AppTheme.bodyMedium.copyWith(fontSize: 11),
                ),
              ],
            ),
            const Spacer(),
            // Live scanning indicator dot
            AnimatedContainer(
              duration: const Duration(milliseconds: 400),
              width: 10,
              height: 10,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: isScanning ? AppTheme.success : AppTheme.textDisabled,
                boxShadow: isScanning
                    ? [
                        BoxShadow(
                            color: AppTheme.success.withValues(alpha: 0.6),
                            blurRadius: 8)
                      ]
                    : null,
              ),
            ),
            const SizedBox(width: 12),
            IconButton(
              icon: const Icon(Icons.history_rounded,
                  color: AppTheme.textSecondary),
              onPressed: () {/* TODO: navigate to history */},
              tooltip: 'Scan history',
            ),
          ],
        ),
      ),
    );
  }
}

class _BottomBar extends StatelessWidget {
  final bool isScanning;
  final bool hasMatch;
  final VoidCallback onToggleScan;
  final VoidCallback onClear;

  const _BottomBar({
    required this.isScanning,
    required this.hasMatch,
    required this.onToggleScan,
    required this.onClear,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).padding.bottom + 20,
        top: 20,
        left: 24,
        right: 24,
      ),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.bottomCenter,
          end: Alignment.topCenter,
          colors: [Colors.black.withValues(alpha: 0.85), Colors.transparent],
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          _CircleButton(
            icon: Icons.delete_sweep_outlined,
            label: 'Clear',
            color: AppTheme.textSecondary,
            onTap: onClear,
          ),
          GestureDetector(
            onTap: onToggleScan,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 250),
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: hasMatch
                    ? AppTheme.success
                    : isScanning
                        ? AppTheme.danger
                        : AppTheme.primaryBlue,
                boxShadow: [
                  BoxShadow(
                    color: (hasMatch
                            ? AppTheme.success
                            : isScanning
                                ? AppTheme.danger
                                : AppTheme.primaryBlue)
                        .withValues(alpha: 0.5),
                    blurRadius: 24,
                    spreadRadius: 4,
                  ),
                ],
              ),
              child: Icon(
                hasMatch
                    ? Icons.check_rounded
                    : isScanning
                        ? Icons.stop_rounded
                        : Icons.qr_code_scanner_rounded,
                color: Colors.white,
                size: 32,
              ),
            ),
          ),
          _CircleButton(
            icon: Icons.settings_outlined,
            label: 'Settings',
            color: AppTheme.textSecondary,
            onTap: () {/* TODO */},
          ),
        ],
      ),
    );
  }
}

class _CircleButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  const _CircleButton({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: AppTheme.darkCard.withValues(alpha: 0.85),
              border: Border.all(color: AppTheme.darkBorder),
            ),
            child: Icon(icon, color: color, size: 22),
          ),
          const SizedBox(height: 6),
          Text(label,
              style: AppTheme.bodyMedium
                  .copyWith(fontSize: 11, color: color)),
        ],
      ),
    );
  }
}
