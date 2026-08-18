import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../core/services/hive_service.dart';
import '../../../core/services/tts_service.dart';
import '../../../core/services/voice_service.dart';
import '../../../core/theme/app_theme.dart';

/// First-launch onboarding screen.
///
/// Fully accessible: VUI starts immediately, every field has a mic button
/// for voice dictation. Users can navigate completely by voice.
class OnboardingScreen extends StatefulWidget {
  final VoidCallback onComplete;
  const OnboardingScreen({super.key, required this.onComplete});

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final _formKey           = GlobalKey<FormState>();
  final _nameCtrl          = TextEditingController();
  final _caretakerNameCtrl = TextEditingController();
  final _relationshipCtrl  = TextEditingController();
  final _phoneCtrl         = TextEditingController();

  bool _saving = false;
  int  _page   = 0; // 0=welcome, 1=your name, 2=caretaker info

  // Dictation state per field
  bool _dictatingName         = false;
  bool _dictatingCaretaker    = false;
  bool _dictatingRelationship = false;
  bool _dictatingPhone        = false;

  @override
  void initState() {
    super.initState();
    // Kick off VUI welcome immediately.
    _speakWelcome();
  }

  Future<void> _speakWelcome() async {
    await Future.delayed(const Duration(milliseconds: 600));
    if (!mounted) return;
    await TtsService.instance.speak(
      'Welcome to MedScan. '
      'Scan your medicine. Hear the details. Stay safe. '
      'Say "Get Started" to continue, or tap the button.',
    );
    // Start listening for "get started" voice command.
    final ok = await VoiceService.instance.init();
    if (!ok || !mounted) return;
    _listenForGetStarted();
  }

  void _listenForGetStarted() {
    // Re-use VoiceService's push-to-talk for a simple "get started" intent.
    // onScan fires on: "start", "begin", "go", "scan" — matches "Get Started".
    VoiceService.instance.startCommandListen(
      onScan: () {
        if (!mounted) return;
        HapticFeedback.heavyImpact();
        _nextPage();
      },
      onStop: () {},  // unused on welcome page
    );
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _caretakerNameCtrl.dispose();
    _relationshipCtrl.dispose();
    _phoneCtrl.dispose();
    super.dispose();
  }

  Future<void> _finish() async {
    if (!_formKey.currentState!.validate()) return;
    HapticFeedback.heavyImpact();
    setState(() => _saving = true);

    HiveService.instance.userName         = _nameCtrl.text.trim();
    HiveService.instance.caretakerName    = _caretakerNameCtrl.text.trim();
    HiveService.instance.caretakerRelationship = _relationshipCtrl.text.trim();
    HiveService.instance.caretakerPhone   = _phoneCtrl.text.trim();
    HiveService.instance.onboardingComplete = true;

    final name = _nameCtrl.text.trim();
    await TtsService.instance.speak(
      'Setup complete. Welcome, $name. You are ready to use MedScan.',
    );

    widget.onComplete();
  }

  void _nextPage() {
    HapticFeedback.selectionClick();
    setState(() => _page++);
    if (_page == 1) {
      TtsService.instance.speak(
        'What is your name? Tap the microphone or type below.',
      );
    } else if (_page == 2) {
      TtsService.instance.speak(
        'Who is your caretaker? Enter their name, relationship to you, and phone number.',
      );
    }
  }

  // ── Mic dictation ──────────────────────────────────────────────────────────

  Future<void> _dictate({
    required bool Function() isActive,
    required void Function(bool) setActive,
    required TextEditingController controller,
    required String prompt,
  }) async {
    if (isActive()) return;
    setActive(true);
    setState(() {});
    HapticFeedback.heavyImpact();
    await TtsService.instance.speak(prompt);

    final ok = await VoiceService.instance.init();
    if (!ok) {
      setActive(false);
      if (mounted) setState(() {});
      await TtsService.instance.speak('Microphone not available.');
      return;
    }

    await VoiceService.instance.listenDictation(
      onResult: (text) {
        controller.text = text;
        setActive(false);
        if (mounted) setState(() {});
        HapticFeedback.selectionClick();
      },
      onTimeout: () {
        setActive(false);
        if (mounted) setState(() {});
      },
    );
  }

  // ── Build ──────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.darkBackground,
      body: SafeArea(
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 350),
          transitionBuilder: (child, anim) => FadeTransition(
            opacity: anim,
            child: SlideTransition(
              position: Tween<Offset>(
                begin: const Offset(0.05, 0),
                end: Offset.zero,
              ).animate(anim),
              child: child,
            ),
          ),
          child: _page == 0
              ? _WelcomePage(
                  key: const ValueKey('welcome'),
                  onNext: _nextPage,
                )
              : _page == 1
                  ? _YourNamePage(
                      key: const ValueKey('yourname'),
                      controller: _nameCtrl,
                      isDictating: _dictatingName,
                      onMic: () => _dictate(
                        isActive: () => _dictatingName,
                        setActive: (v) => _dictatingName = v,
                        controller: _nameCtrl,
                        prompt: 'Say your name.',
                      ),
                      onNext: _nextPage,
                    )
                  : _CaretakerPage(
                      key: const ValueKey('caretaker'),
                      formKey: _formKey,
                      nameCtrl: _nameCtrl,
                      caretakerNameCtrl: _caretakerNameCtrl,
                      relationshipCtrl: _relationshipCtrl,
                      phoneCtrl: _phoneCtrl,
                      isDictatingCaretaker: _dictatingCaretaker,
                      isDictatingRelationship: _dictatingRelationship,
                      isDictatingPhone: _dictatingPhone,
                      onMicCaretaker: () => _dictate(
                        isActive: () => _dictatingCaretaker,
                        setActive: (v) => _dictatingCaretaker = v,
                        controller: _caretakerNameCtrl,
                        prompt: 'Say your caretaker name.',
                      ),
                      onMicRelationship: () => _dictate(
                        isActive: () => _dictatingRelationship,
                        setActive: (v) => _dictatingRelationship = v,
                        controller: _relationshipCtrl,
                        prompt: 'Say their relationship, for example: daughter, son, nurse.',
                      ),
                      onMicPhone: () => _dictate(
                        isActive: () => _dictatingPhone,
                        setActive: (v) => _dictatingPhone = v,
                        controller: _phoneCtrl,
                        prompt: 'Say the phone number.',
                      ),
                      saving: _saving,
                      onFinish: _finish,
                    ),
        ),
      ),
    );
  }
}

// ── Welcome page ──────────────────────────────────────────────────────────────

class _WelcomePage extends StatelessWidget {
  final VoidCallback onNext;
  const _WelcomePage({super.key, required this.onNext});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Spacer(),

          // Giant logo
          Center(
            child: Container(
              width: 120,
              height: 120,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: const LinearGradient(
                  colors: [AppTheme.primaryBlue, AppTheme.accent],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                boxShadow: [
                  BoxShadow(
                    color: AppTheme.accent.withValues(alpha: 0.45),
                    blurRadius: 48,
                    spreadRadius: 6,
                  ),
                ],
              ),
              child: const Icon(Icons.medication_rounded,
                  color: Colors.black, size: 60),
            ),
          ),

          const SizedBox(height: 36),

          // Giant, simple headline — no jargon
          Text(
            'MedScan',
            style: AppTheme.displayLarge.copyWith(
              fontSize: 48,
              fontWeight: FontWeight.w900,
              letterSpacing: -0.5,
            ),
            textAlign: TextAlign.center,
          ),

          const SizedBox(height: 24),

          // Three bold benefit lines — massive, readable
          _BigLine('📷  Scan your medicine.'),
          const SizedBox(height: 12),
          _BigLine('🔊  Hear the details.'),
          const SizedBox(height: 12),
          _BigLine('🔒  Secure. Offline. Always.'),

          const Spacer(),

          // Voice hint
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: AppTheme.darkCard,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppTheme.accent.withValues(alpha: 0.3)),
            ),
            child: Row(
              children: [
                const Icon(Icons.mic_rounded, color: AppTheme.accent, size: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Say "Get Started" to continue by voice',
                    style: AppTheme.bodyMedium,
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 16),

          // Massive CTA — full-width, very tall
          Semantics(
            button: true,
            label: 'Get Started',
            child: GestureDetector(
              onTap: onNext,
              child: Container(
                height: 80,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(20),
                  color: AppTheme.accent,
                  boxShadow: [
                    BoxShadow(
                      color: AppTheme.accent.withValues(alpha: 0.45),
                      blurRadius: 28,
                      offset: const Offset(0, 10),
                    ),
                  ],
                ),
                child: Center(
                  child: Text(
                    'GET STARTED',
                    style: AppTheme.labelLarge.copyWith(
                      color: Colors.black,
                      fontSize: 22,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 2,
                    ),
                  ),
                ),
              ),
            ),
          ),

          const SizedBox(height: 32),
        ],
      ),
    );
  }
}

class _BigLine extends StatelessWidget {
  final String text;
  const _BigLine(this.text);
  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: AppTheme.headlineMedium.copyWith(
        fontSize: 22,
        fontWeight: FontWeight.w700,
        color: AppTheme.textPrimary,
        height: 1.3,
      ),
      textAlign: TextAlign.center,
    );
  }
}

// ── Your name page ────────────────────────────────────────────────────────────

class _YourNamePage extends StatelessWidget {
  final TextEditingController controller;
  final bool isDictating;
  final VoidCallback onMic;
  final VoidCallback onNext;

  const _YourNamePage({
    super.key,
    required this.controller,
    required this.isDictating,
    required this.onMic,
    required this.onNext,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Spacer(),
          const Icon(Icons.person_rounded,
              color: AppTheme.accent, size: 72),
          const SizedBox(height: 24),
          Text(
            'What is your name?',
            style: AppTheme.displayLarge.copyWith(fontSize: 32),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 10),
          Text(
            'MedScan will greet you by name.',
            style: AppTheme.bodyMedium.copyWith(fontSize: 16),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 36),
          _VoiceField(
            controller: controller,
            hint: 'e.g. Ahmad',
            label: 'Your Name',
            isDictating: isDictating,
            onMic: onMic,
            keyboardType: TextInputType.name,
          ),
          const Spacer(),
          _BigButton(
            label: 'CONTINUE',
            onTap: () {
              if (controller.text.trim().isEmpty) {
                TtsService.instance.speak('Please enter your name.');
                return;
              }
              onNext();
            },
          ),
          const SizedBox(height: 32),
        ],
      ),
    );
  }
}

// ── Caretaker info page ───────────────────────────────────────────────────────

class _CaretakerPage extends StatelessWidget {
  final GlobalKey<FormState> formKey;
  final TextEditingController nameCtrl;
  final TextEditingController caretakerNameCtrl;
  final TextEditingController relationshipCtrl;
  final TextEditingController phoneCtrl;
  final bool isDictatingCaretaker;
  final bool isDictatingRelationship;
  final bool isDictatingPhone;
  final VoidCallback onMicCaretaker;
  final VoidCallback onMicRelationship;
  final VoidCallback onMicPhone;
  final bool saving;
  final VoidCallback onFinish;

  const _CaretakerPage({
    super.key,
    required this.formKey,
    required this.nameCtrl,
    required this.caretakerNameCtrl,
    required this.relationshipCtrl,
    required this.phoneCtrl,
    required this.isDictatingCaretaker,
    required this.isDictatingRelationship,
    required this.isDictatingPhone,
    required this.onMicCaretaker,
    required this.onMicRelationship,
    required this.onMicPhone,
    required this.saving,
    required this.onFinish,
  });

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
      child: Form(
        key: formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 12),
            const Icon(Icons.favorite_rounded,
                color: AppTheme.danger, size: 60),
            const SizedBox(height: 20),
            Text(
              'Who takes care of you?',
              style: AppTheme.displayLarge.copyWith(fontSize: 30),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              'This contact will be called in an emergency.',
              style: AppTheme.bodyMedium.copyWith(fontSize: 16),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 36),

            Text('Caretaker Name',
                style: AppTheme.labelLarge.copyWith(
                    color: AppTheme.textSecondary, fontSize: 13)),
            const SizedBox(height: 8),
            _VoiceField(
              controller: caretakerNameCtrl,
              hint: 'e.g. Siti',
              label: 'Caretaker Name',
              isDictating: isDictatingCaretaker,
              onMic: onMicCaretaker,
              keyboardType: TextInputType.name,
            ),

            const SizedBox(height: 20),
            Text('Relationship to You',
                style: AppTheme.labelLarge.copyWith(
                    color: AppTheme.textSecondary, fontSize: 13)),
            const SizedBox(height: 8),
            _VoiceField(
              controller: relationshipCtrl,
              hint: 'e.g. Daughter, Nurse, Spouse',
              label: 'Relationship',
              isDictating: isDictatingRelationship,
              onMic: onMicRelationship,
              keyboardType: TextInputType.text,
            ),

            const SizedBox(height: 20),
            Text('Caretaker Phone Number',
                style: AppTheme.labelLarge.copyWith(
                    color: AppTheme.textSecondary, fontSize: 13)),
            const SizedBox(height: 8),
            _VoiceField(
              controller: phoneCtrl,
              hint: 'e.g. +60 12-345 6789',
              label: 'Phone Number',
              isDictating: isDictatingPhone,
              onMic: onMicPhone,
              keyboardType: TextInputType.phone,
              validator: (v) {
                if (v == null || v.trim().length < 7) {
                  return 'Please enter a valid phone number';
                }
                return null;
              },
            ),

            const SizedBox(height: 40),

            _BigButton(
              label: saving ? '…' : 'FINISH SETUP',
              onTap: saving ? null : onFinish,
              color: AppTheme.success,
            ),
            const SizedBox(height: 32),
          ],
        ),
      ),
    );
  }
}

// ── Shared micro-widgets ──────────────────────────────────────────────────────

class _VoiceField extends StatelessWidget {
  final TextEditingController controller;
  final String hint;
  final String label;
  final bool isDictating;
  final VoidCallback onMic;
  final TextInputType keyboardType;
  final String? Function(String?)? validator;

  const _VoiceField({
    required this.controller,
    required this.hint,
    required this.label,
    required this.isDictating,
    required this.onMic,
    required this.keyboardType,
    this.validator,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: TextFormField(
            controller: controller,
            keyboardType: keyboardType,
            style: AppTheme.bodyLarge.copyWith(fontSize: 18),
            decoration: InputDecoration(
              hintText: hint,
              labelText: label,
              labelStyle: AppTheme.bodyMedium,
              contentPadding: const EdgeInsets.symmetric(
                  horizontal: 18, vertical: 18),
            ),
            validator: validator,
          ),
        ),
        const SizedBox(width: 10),
        Semantics(
          button: true,
          label: isDictating ? 'Listening…' : 'Tap to dictate $label by voice',
          child: GestureDetector(
            onTap: onMic,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              width: 56,
              height: 56,
              margin: const EdgeInsets.only(top: 2),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: isDictating
                    ? AppTheme.accent
                    : AppTheme.darkCard,
                border: Border.all(
                  color: isDictating
                      ? AppTheme.accent
                      : AppTheme.darkBorder,
                  width: 2,
                ),
                boxShadow: isDictating
                    ? [
                        BoxShadow(
                          color: AppTheme.accent.withValues(alpha: 0.5),
                          blurRadius: 14,
                        ),
                      ]
                    : null,
              ),
              child: Icon(
                isDictating ? Icons.hearing_rounded : Icons.mic_rounded,
                color: isDictating ? Colors.black : AppTheme.textSecondary,
                size: 26,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _BigButton extends StatelessWidget {
  final String label;
  final VoidCallback? onTap;
  final Color color;

  const _BigButton({
    required this.label,
    required this.onTap,
    this.color = AppTheme.accent,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          height: 74,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            color: onTap == null ? AppTheme.darkCard : color,
            boxShadow: onTap == null
                ? null
                : [
                    BoxShadow(
                      color: color.withValues(alpha: 0.4),
                      blurRadius: 24,
                      offset: const Offset(0, 8),
                    ),
                  ],
          ),
          child: Center(
            child: Text(
              label,
              style: AppTheme.labelLarge.copyWith(
                color: onTap == null ? AppTheme.textSecondary : Colors.black,
                fontSize: 20,
                fontWeight: FontWeight.w900,
                letterSpacing: 1.5,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
