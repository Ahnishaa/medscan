import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:local_auth/local_auth.dart';
import '../../../core/services/hive_service.dart';
import '../../../core/theme/app_theme.dart';

/// Biometric + PIN authentication screen.
///
/// Flow:
///   1. On mount, immediately attempt biometric auth (fingerprint / Face ID).
///   2. If biometrics succeed → call [onAuthenticated].
///   3. If biometrics are unavailable or the user taps "Use PIN" → show PIN pad.
///   4. PIN pad validates a 6-digit code.
///   5. Any failure shows an accessible error and a retry affordance.
class AuthScreen extends StatefulWidget {
  final VoidCallback onAuthenticated;

  const AuthScreen({super.key, required this.onAuthenticated});

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

// ── Modes ──────────────────────────────────────────────────────────────────────

enum _AuthMode { biometric, pin }

enum _AuthStatus { idle, authenticating, success, failed, unavailable }

// ── State ──────────────────────────────────────────────────────────────────────

class _AuthScreenState extends State<AuthScreen>
    with SingleTickerProviderStateMixin {
  final LocalAuthentication _auth = LocalAuthentication();

  _AuthMode _mode = _AuthMode.biometric;
  _AuthStatus _status = _AuthStatus.idle;

  String _errorMessage = '';
  bool _hasBiometrics = false;

  // PIN entry state
  // Read from Hive so Reset PIN in Settings takes immediate effect.
  // Falls back to '123456' if no PIN has ever been saved.
  String get _correctPin => HiveService.instance.savedPin ?? '123456';
  String _enteredPin = '';
  bool _pinShaking = false;

  // Animation controller for the fingerprint icon pulse
  late final AnimationController _pulseCtrl;
  late final Animation<double> _pulseAnim;

  @override
  void initState() {
    super.initState();

    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    )..repeat(reverse: true);

    _pulseAnim = Tween<double>(begin: 0.85, end: 1.0).animate(
      CurvedAnimation(parent: _pulseCtrl, curve: Curves.easeInOut),
    );

    _checkBiometricsAndPrompt();
  }

  @override
  void dispose() {
    _pulseCtrl.dispose();
    super.dispose();
  }

  // ── Biometric flow ─────────────────────────────────────────────────────────

  Future<void> _checkBiometricsAndPrompt() async {
    final canCheck = await _auth.canCheckBiometrics;
    final isSupported = await _auth.isDeviceSupported();
    setState(() => _hasBiometrics = canCheck && isSupported);

    if (_hasBiometrics) {
      await _attemptBiometric();
    } else {
      setState(() {
        _mode = _AuthMode.pin;
        _status = _AuthStatus.unavailable;
        _errorMessage = 'Biometrics not available on this device.';
      });
    }
  }

  Future<void> _attemptBiometric() async {
    if (_status == _AuthStatus.authenticating) return;
    setState(() {
      _status = _AuthStatus.authenticating;
      _errorMessage = '';
    });

    try {
      final didAuth = await _auth
          .authenticate(
            localizedReason: 'Authenticate to access your medication scanner',
            options: const AuthenticationOptions(
              biometricOnly: true,
              stickyAuth: true,
            ),
          )
          .timeout(
            const Duration(seconds: 10),
            onTimeout: () => false, // treat timeout as cancellation
          );

      if (!mounted) return;

      if (didAuth) {
        _onSuccess();
      } else {
        // User cancelled — fall straight to PIN so they are never locked out.
        _switchToPin();
      }
    } on PlatformException catch (e) {
      if (!mounted) return;
      // Any platform error immediately falls back to PIN.
      setState(() {
        _mode = _AuthMode.pin;
        _status = _AuthStatus.failed;
        _errorMessage = _friendlyAuthError(e.code);
      });
    } catch (_) {
      if (!mounted) return;
      // Unknown error — fall back to PIN silently.
      _switchToPin();
    }
  }

  String _friendlyAuthError(String code) {
    switch (code) {
      case 'NotAvailable':
        return 'Biometrics not set up on this device.';
      case 'LockedOut':
        return 'Too many attempts. Please use your PIN.';
      case 'PermanentlyLockedOut':
        return 'Biometrics locked. Please use your PIN.';
      default:
        return 'Biometrics failed. Tap to retry.';
    }
  }

  // ── PIN flow ───────────────────────────────────────────────────────────────

  void _onPinDigit(String digit) {
    if (_enteredPin.length >= 6) return;
    setState(() => _enteredPin += digit);

    if (_enteredPin.length == 6) {
      _validatePin();
    }
  }

  void _onPinDelete() {
    if (_enteredPin.isEmpty) return;
    setState(() =>
        _enteredPin = _enteredPin.substring(0, _enteredPin.length - 1));
  }

  Future<void> _validatePin() async {
    await Future.delayed(const Duration(milliseconds: 120));
    if (_enteredPin == _correctPin) {
      _onSuccess();
    } else {
      setState(() => _pinShaking = true);
      HapticFeedback.vibrate();
      await Future.delayed(const Duration(milliseconds: 500));
      if (mounted) {
        setState(() {
          _pinShaking = false;
          _enteredPin = '';
          _errorMessage = 'Incorrect PIN. Please try again.';
        });
      }
    }
  }

  void _onSuccess() {
    setState(() => _status = _AuthStatus.success);
    HapticFeedback.heavyImpact();
    Future.delayed(const Duration(milliseconds: 400), widget.onAuthenticated);
  }

  void _switchToPin() {
    setState(() {
      _mode = _AuthMode.pin;
      _status = _AuthStatus.idle;
      _errorMessage = '';
      _enteredPin = '';
    });
  }

  void _switchToBiometric() {
    setState(() {
      _mode = _AuthMode.biometric;
      _status = _AuthStatus.idle;
      _errorMessage = '';
      _enteredPin = '';
    });
    _attemptBiometric();
  }

  // ── Build ──────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final isSuccess = _status == _AuthStatus.success;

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
              child: isSuccess
                  ? const _SuccessView(key: ValueKey('success'))
                  : _mode == _AuthMode.biometric
                      ? _BiometricView(
                          key: const ValueKey('biometric'),
                          status: _status,
                          pulseAnim: _pulseAnim,
                          hasBiometrics: _hasBiometrics,
                          errorMessage: _errorMessage,
                          onRetry: _attemptBiometric,
                          onUsePin: _switchToPin,
                        )
                      : _PinView(
                          key: const ValueKey('pin'),
                          enteredPin: _enteredPin,
                          isShaking: _pinShaking,
                          errorMessage: _errorMessage,
                          hasBiometrics: _hasBiometrics,
                          onDigit: _onPinDigit,
                          onDelete: _onPinDelete,
                          onUseBiometric: _switchToBiometric,
                        ),
            ),
          ),

          // ── DEV-MODE bypass ───────────────────────────────────────────────
          // TODO: Remove before production release.
          if (!isSuccess)
            Positioned(
              bottom: MediaQuery.of(context).padding.bottom + 12,
              left: 0,
              right: 0,
              child: Center(
                child: Semantics(
                  button: true,
                  label: 'Bypass authentication — developer mode only',
                  child: TextButton(
                    onPressed: widget.onAuthenticated,
                    style: TextButton.styleFrom(
                      foregroundColor:
                          AppTheme.textSecondary.withValues(alpha: 0.55),
                    ),
                    child: const Text(
                      'Bypass Auth (Dev Mode)',
                      style: TextStyle(fontSize: 11),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// ── Biometric view ─────────────────────────────────────────────────────────────

class _BiometricView extends StatelessWidget {
  final _AuthStatus status;
  final Animation<double> pulseAnim;
  final bool hasBiometrics;
  final String errorMessage;
  final VoidCallback onRetry;
  final VoidCallback onUsePin;

  const _BiometricView({
    super.key,
    required this.status,
    required this.pulseAnim,
    required this.hasBiometrics,
    required this.errorMessage,
    required this.onRetry,
    required this.onUsePin,
  });

  @override
  Widget build(BuildContext context) {
    final isLoading = status == _AuthStatus.authenticating;
    final isFailed = status == _AuthStatus.failed;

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
          const SizedBox(height: 8),
          Text(
            'Your private medication assistant',
            style: AppTheme.bodyMedium,
            textAlign: TextAlign.center,
          ),

          const SizedBox(height: 64),

          // ── Fingerprint prompt ─────────────────────────────────────────────
          GestureDetector(
            onTap: isLoading ? null : onRetry,
            child: ScaleTransition(
              scale: isLoading
                  ? pulseAnim
                  : const AlwaysStoppedAnimation(1.0),
              child: Container(
                width: 96,
                height: 96,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: isFailed
                      ? AppTheme.danger.withValues(alpha: 0.12)
                      : isLoading
                          ? AppTheme.primaryBlue.withValues(alpha: 0.12)
                          : AppTheme.darkCard,
                  border: Border.all(
                    color: isFailed
                        ? AppTheme.danger.withValues(alpha: 0.6)
                        : isLoading
                            ? AppTheme.primaryBlue
                            : AppTheme.darkBorder,
                    width: 2,
                  ),
                  boxShadow: isLoading
                      ? [
                          BoxShadow(
                            color:
                                AppTheme.primaryBlue.withValues(alpha: 0.30),
                            blurRadius: 24,
                            spreadRadius: 4,
                          ),
                        ]
                      : null,
                ),
                child: isLoading
                    ? const Center(
                        child: CircularProgressIndicator(
                          color: AppTheme.primaryBlue,
                          strokeWidth: 2.5,
                        ),
                      )
                    : Icon(
                        Icons.fingerprint_rounded,
                        color:
                            isFailed ? AppTheme.danger : AppTheme.primaryBlue,
                        size: 52,
                      ),
              ),
            ),
          ),

          const SizedBox(height: 20),

          // ── Status text ────────────────────────────────────────────────────
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 200),
            child: Text(
              key: ValueKey(errorMessage + status.name),
              isLoading
                  ? 'Authenticating…'
                  : isFailed && errorMessage.isNotEmpty
                      ? errorMessage
                      : 'Touch the sensor or tap to authenticate',
              style: AppTheme.bodyMedium.copyWith(
                color:
                    isFailed ? AppTheme.danger : AppTheme.textSecondary,
              ),
              textAlign: TextAlign.center,
            ),
          ),

          if (isFailed) ...[
            const SizedBox(height: 8),
            TextButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded, size: 16),
              label: const Text('Retry'),
              style: TextButton.styleFrom(
                foregroundColor: AppTheme.primaryBlue,
              ),
            ),
          ],

          const SizedBox(height: 48),

          // ── Use PIN button ─────────────────────────────────────────────────
          OutlinedButton.icon(
            onPressed: onUsePin,
            icon: const Icon(Icons.pin_outlined, size: 18),
            label: const Text('Use PIN instead'),
            style: OutlinedButton.styleFrom(
              foregroundColor: AppTheme.textSecondary,
              side: const BorderSide(color: AppTheme.darkBorder),
              padding:
                  const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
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
  final String enteredPin;
  final bool isShaking;
  final String errorMessage;
  final bool hasBiometrics;
  final ValueChanged<String> onDigit;
  final VoidCallback onDelete;
  final VoidCallback onUseBiometric;

  const _PinView({
    super.key,
    required this.enteredPin,
    required this.isShaking,
    required this.errorMessage,
    required this.hasBiometrics,
    required this.onDigit,
    required this.onDelete,
    required this.onUseBiometric,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 32),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.lock_outline_rounded,
              color: AppTheme.accent, size: 40),
          const SizedBox(height: 16),
          Text('Enter PIN', style: AppTheme.headlineMedium),
          const SizedBox(height: 8),
          Text(
            'Enter your 6-digit security PIN',
            style: AppTheme.bodyMedium,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 40),

          // ── PIN dots ──────────────────────────────────────────────────────
          _PinDots(
            length: 6,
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

          const SizedBox(height: 28),

          // ── Switch back to biometrics ─────────────────────────────────────
          if (hasBiometrics)
            TextButton.icon(
              onPressed: onUseBiometric,
              icon: const Icon(Icons.fingerprint_rounded, size: 18),
              label: const Text('Use biometrics'),
              style: TextButton.styleFrom(
                foregroundColor: AppTheme.textSecondary,
              ),
            ),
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
            margin: const EdgeInsets.symmetric(horizontal: 8),
            width: 16,
            height: 16,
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
          Text('Authenticated', style: AppTheme.headlineMedium),
          const SizedBox(height: 8),
          Text('Opening MedScan\u2026', style: AppTheme.bodyMedium),
        ],
      ),
    );
  }
}
