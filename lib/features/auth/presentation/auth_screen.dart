import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../core/services/hive_service.dart';
import '../../../core/services/voice_service.dart';
import '../../../core/theme/app_theme.dart';

/// PIN-only authentication screen (biometric/fingerprint removed).
///
/// Flow (first-time user — no PIN saved yet):
///   1. Show 4-digit PIN setup (create new PIN).
///   2. Confirm PIN entry.
///   3. Save PIN, then immediately trigger the Audio Guidebook via VoiceService.
///   4. Call [onAuthenticated] when the guidebook finishes.
///
/// Flow (returning user — PIN already saved):
///   1. Show 4-digit PIN entry.
///   2. Validate against saved PIN.
///   3. Call [onAuthenticated] on success.
class AuthScreen extends StatefulWidget {
  final VoidCallback onAuthenticated;

  const AuthScreen({super.key, required this.onAuthenticated});

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

// ── Modes ──────────────────────────────────────────────────────────────────────

enum _PinScreenMode {
  /// First-time user: create a new 4-digit PIN.
  setup,

  /// First-time user: re-enter the new PIN to confirm it.
  confirm,

  /// Returning user: enter existing 4-digit PIN to authenticate.
  enter,
}

// ── State ──────────────────────────────────────────────────────────────────────

class _AuthScreenState extends State<AuthScreen> {
  /// Mode is determined once on init and never changes mid-session.
  late _PinScreenMode _mode;

  /// The first PIN entered during setup (held until confirm step).
  String _setupPin = '';

  /// The currently entered digits (cleared on each attempt / confirmation).
  String _enteredPin = '';

  bool _pinShaking  = false;
  bool _isSuccess   = false;
  String _errorMessage = '';

  static const int _pinLength = 4;

  @override
  void initState() {
    super.initState();
    _mode = HiveService.instance.savedPin == null
        ? _PinScreenMode.setup
        : _PinScreenMode.enter;
  }

  // ── PIN digit entry ────────────────────────────────────────────────────────

  void _onPinDigit(String digit) {
    if (_enteredPin.length >= _pinLength) return;
    setState(() {
      _enteredPin += digit;
      _errorMessage = '';
    });
    if (_enteredPin.length == _pinLength) {
      _onPinComplete();
    }
  }

  void _onPinDelete() {
    if (_enteredPin.isEmpty) return;
    setState(() {
      _enteredPin = _enteredPin.substring(0, _enteredPin.length - 1);
      _errorMessage = '';
    });
  }

  // ── PIN completion logic ───────────────────────────────────────────────────

  Future<void> _onPinComplete() async {
    await Future.delayed(const Duration(milliseconds: 120));
    if (!mounted) return;

    switch (_mode) {
      case _PinScreenMode.setup:
        // Store first entry, move to confirm step.
        setState(() {
          _setupPin = _enteredPin;
          _enteredPin = '';
          _mode = _PinScreenMode.confirm;
          _errorMessage = '';
        });
        break;

      case _PinScreenMode.confirm:
        if (_enteredPin == _setupPin) {
          // PINs match — save and play guidebook.
          HiveService.instance.savedPin = _enteredPin;
          await _triggerGuidebook();
        } else {
          _shakeAndReset('PINs do not match. Please try again.');
          // Reset back to setup so user creates a fresh PIN.
          await Future.delayed(const Duration(milliseconds: 500));
          if (mounted) {
            setState(() {
              _setupPin = '';
              _mode = _PinScreenMode.setup;
            });
          }
        }
        break;

      case _PinScreenMode.enter:
        if (_enteredPin == (HiveService.instance.savedPin ?? '')) {
          _onSuccess();
        } else {
          _shakeAndReset('Incorrect PIN. Please try again.');
        }
        break;
    }
  }

  void _shakeAndReset(String message) {
    HapticFeedback.vibrate();
    setState(() => _pinShaking = true);
    Future.delayed(const Duration(milliseconds: 500), () {
      if (mounted) {
        setState(() {
          _pinShaking = false;
          _enteredPin = '';
          _errorMessage = message;
        });
      }
    });
  }

  /// Called when a returning user's PIN is validated successfully.
  void _onSuccess() {
    setState(() => _isSuccess = true);
    HapticFeedback.heavyImpact();
    Future.delayed(const Duration(milliseconds: 400), widget.onAuthenticated);
  }

  /// Called after a new PIN is set up. Plays the mandatory Audio Guidebook,
  /// then calls [onAuthenticated] when the guidebook completes.
  Future<void> _triggerGuidebook() async {
    setState(() => _isSuccess = true);
    HapticFeedback.heavyImpact();

    final ok = await VoiceService.instance.init();
    if (!ok || !mounted) {
      // Voice not available — skip guidebook and proceed directly.
      widget.onAuthenticated();
      return;
    }

    await VoiceService.instance.playAudioGuidebook(
      onComplete: () {
        if (mounted) widget.onAuthenticated();
      },
    );
  }

  // ── Helpers ────────────────────────────────────────────────────────────────

  String get _title {
    switch (_mode) {
      case _PinScreenMode.setup:
        return 'Create Your PIN';
      case _PinScreenMode.confirm:
        return 'Confirm Your PIN';
      case _PinScreenMode.enter:
        return 'Enter PIN';
    }
  }

  String get _subtitle {
    switch (_mode) {
      case _PinScreenMode.setup:
        return 'Choose a 4-digit PIN to secure MedScan.';
      case _PinScreenMode.confirm:
        return 'Enter the same PIN again to confirm.';
      case _PinScreenMode.enter:
        return 'Enter your 4-digit security PIN.';
    }
  }

  // ── Build ──────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.darkBackground,
      body: Stack(
        children: [
          // ── Ambient glow ─────────────────────────────────────────────────
          Positioned(
            top: -80,
            left: -60,
            child: Container(
              width: 320,
              height: 320,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [
                    AppTheme.primaryBlue.withValues(alpha: 0.18),
                    Colors.transparent,
                  ],
                ),
              ),
            ),
          ),
          Positioned(
            bottom: -100,
            right: -80,
            child: Container(
              width: 280,
              height: 280,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [
                    AppTheme.accent.withValues(alpha: 0.12),
                    Colors.transparent,
                  ],
                ),
              ),
            ),
          ),

          // ── Content ──────────────────────────────────────────────────────
          SafeArea(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 350),
              transitionBuilder: (child, anim) => FadeTransition(
                opacity: anim,
                child: SlideTransition(
                  position: Tween<Offset>(
                    begin: const Offset(0, 0.04),
                    end: Offset.zero,
                  ).animate(anim),
                  child: child,
                ),
              ),
              child: _isSuccess
                  ? const _SuccessView(key: ValueKey('success'))
                  : _PinView(
                      key: ValueKey(_mode.name),
                      title: _title,
                      subtitle: _subtitle,
                      enteredPin: _enteredPin,
                      pinLength: _pinLength,
                      isShaking: _pinShaking,
                      errorMessage: _errorMessage,
                      onDigit: _onPinDigit,
                      onDelete: _onPinDelete,
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

// ── PIN view ───────────────────────────────────────────────────────────────────

class _PinView extends StatelessWidget {
  final String title;
  final String subtitle;
  final String enteredPin;
  final int pinLength;
  final bool isShaking;
  final String errorMessage;
  final ValueChanged<String> onDigit;
  final VoidCallback onDelete;

  const _PinView({
    super.key,
    required this.title,
    required this.subtitle,
    required this.enteredPin,
    required this.pinLength,
    required this.isShaking,
    required this.errorMessage,
    required this.onDigit,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 32),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          // ── Logo ──────────────────────────────────────────────────────────
          Container(
            width: 80,
            height: 80,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: const LinearGradient(
                colors: [AppTheme.primaryBlue, AppTheme.accent],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              boxShadow: [
                BoxShadow(
                  color: AppTheme.primaryBlue.withValues(alpha: 0.45),
                  blurRadius: 28,
                  spreadRadius: 2,
                ),
              ],
            ),
            child: const Icon(Icons.medication_rounded,
                color: Colors.white, size: 40),
          ),
          const SizedBox(height: 24),
          Text('MedScan', style: AppTheme.displayLarge),
          const SizedBox(height: 48),

          const Icon(Icons.lock_outline_rounded,
              color: AppTheme.accent, size: 40),
          const SizedBox(height: 16),
          Text(title, style: AppTheme.headlineMedium),
          const SizedBox(height: 8),
          Text(
            subtitle,
            style: AppTheme.bodyMedium,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 40),

          // ── PIN dots ──────────────────────────────────────────────────────
          _PinDots(
            length: pinLength,
            filled: enteredPin.length,
            isShaking: isShaking,
            hasError: errorMessage.isNotEmpty,
          ),

          const SizedBox(height: 12),

          // ── Error message ─────────────────────────────────────────────────
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 200),
            child: errorMessage.isNotEmpty
                ? Text(
                    key: ValueKey(errorMessage),
                    errorMessage,
                    style: AppTheme.bodyMedium
                        .copyWith(color: AppTheme.danger, fontSize: 13),
                    textAlign: TextAlign.center,
                  )
                : const SizedBox(height: 18),
          ),

          const SizedBox(height: 32),

          // ── Number pad ────────────────────────────────────────────────────
          _NumberPad(onDigit: onDigit, onDelete: onDelete),
        ],
      ),
    );
  }
}

// ── PIN dots ───────────────────────────────────────────────────────────────────

class _PinDots extends StatelessWidget {
  final int length;
  final int filled;
  final bool isShaking;
  final bool hasError;

  const _PinDots({
    required this.length,
    required this.filled,
    required this.isShaking,
    required this.hasError,
  });

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: isShaking ? 1.0 : 0.0),
      duration: const Duration(milliseconds: 400),
      curve: isShaking ? Curves.elasticOut : Curves.linear,
      builder: (_, value, child) {
        return Transform.translate(
          offset: Offset(value * 10 * (value % 2 == 0 ? 1 : -1), 0),
          child: child,
        );
      },
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: List.generate(length, (i) {
          final isFilled = i < filled;
          return AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            margin: const EdgeInsets.symmetric(horizontal: 10),
            width: 20,
            height: 20,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: isFilled
                  ? (hasError ? AppTheme.danger : AppTheme.accent)
                  : Colors.transparent,
              border: Border.all(
                color: isFilled
                    ? (hasError ? AppTheme.danger : AppTheme.accent)
                    : AppTheme.darkBorder,
                width: 2,
              ),
            ),
          );
        }),
      ),
    );
  }
}

// ── Number pad ─────────────────────────────────────────────────────────────────

class _NumberPad extends StatelessWidget {
  final ValueChanged<String> onDigit;
  final VoidCallback onDelete;

  const _NumberPad({required this.onDigit, required this.onDelete});

  @override
  Widget build(BuildContext context) {
    const rows = [
      ['1', '2', '3'],
      ['4', '5', '6'],
      ['7', '8', '9'],
      ['', '0', 'del'],
    ];

    return Column(
      children: rows.map((row) {
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: row.map((key) {
              if (key.isEmpty) {
                return const SizedBox(width: 88, height: 64);
              }
              final isDel = key == 'del';
              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: _PadKey(
                  label: key,
                  isDel: isDel,
                  onTap: () => isDel ? onDelete() : onDigit(key),
                ),
              );
            }).toList(),
          ),
        );
      }).toList(),
    );
  }
}

class _PadKey extends StatefulWidget {
  final String label;
  final bool isDel;
  final VoidCallback onTap;

  const _PadKey({
    required this.label,
    required this.isDel,
    required this.onTap,
  });

  @override
  State<_PadKey> createState() => _PadKeyState();
}

class _PadKeyState extends State<_PadKey> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final semanticLabel = widget.isDel ? 'Delete' : 'Number ${widget.label}';
    return Semantics(
      button: true,
      label: semanticLabel,
      child: GestureDetector(
        onTapDown: (_) => setState(() => _pressed = true),
        onTapUp: (_) {
          setState(() => _pressed = false);
          HapticFeedback.selectionClick();
          widget.onTap();
        },
        onTapCancel: () => setState(() => _pressed = false),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 100),
          width: 64,
          height: 64,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: _pressed
                ? AppTheme.primaryBlue.withValues(alpha: 0.25)
                : widget.isDel
                    ? Colors.transparent
                    : AppTheme.darkCard,
            border: widget.isDel
                ? null
                : Border.all(color: AppTheme.darkBorder, width: 1),
          ),
          child: Center(
            child: widget.isDel
                ? const Icon(Icons.backspace_outlined,
                    color: AppTheme.textSecondary, size: 22)
                : Text(
                    widget.label,
                    style: const TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 22,
                      fontWeight: FontWeight.w500,
                      color: AppTheme.textPrimary,
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}

// ── Success view ───────────────────────────────────────────────────────────────

class _SuccessView extends StatelessWidget {
  const _SuccessView({super.key});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 96,
            height: 96,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: AppTheme.success.withValues(alpha: 0.15),
              border: Border.all(
                  color: AppTheme.success.withValues(alpha: 0.6), width: 2),
              boxShadow: [
                BoxShadow(
                  color: AppTheme.success.withValues(alpha: 0.35),
                  blurRadius: 32,
                  spreadRadius: 4,
                ),
              ],
            ),
            child: const Icon(Icons.check_rounded,
                color: AppTheme.success, size: 52),
          ),
          const SizedBox(height: 20),
          Text('PIN Saved', style: AppTheme.headlineMedium),
          const SizedBox(height: 8),
          Text('Playing audio guide…', style: AppTheme.bodyMedium),
        ],
      ),
    );
  }
}
