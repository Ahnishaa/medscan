import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../core/services/hive_service.dart';
import '../../../core/services/tts_service.dart';
import '../../../core/services/voice_service.dart';
import '../../../core/theme/app_theme.dart';

/// First-launch onboarding screen.
///
/// Fully accessible: VUI starts immediately, every field auto-listens for
/// voice input without requiring a mic-tap. The TTS asks the question and
/// automatically opens the listening stream to capture the answer.
///
/// After setup, a mandatory Audio Guidebook plays to teach the user about
/// the "MedScan" wake word and hands-free commands.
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
  int  _page   = 0; // 0=welcome, 1=your name, 2=caretaker info, 3=guidebook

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

    // Transition to the Audio Guidebook page.
    setState(() {
      _saving = false;
      _page = 3;
    });

    // Play the mandatory Audio Guidebook via VoiceService.
    await VoiceService.instance.playAudioGuidebook(
      onComplete: () {
        if (!mounted) return;
        widget.onComplete();
      },
    );
  }

  void _nextPage() {
    HapticFeedback.selectionClick();
    setState(() => _page++);
    if (_page == 1) {
      // STEP 4: Auto-dictation — ask the question, then auto-listen.
      _autoAskName();
    } else if (_page == 2) {
      // Auto-start the caretaker intake flow.
      _autoAskCaretaker();
    }
  }

  // ── STEP 4: Hands-free auto-dictation flows ───────────────────────────────

  /// Asks "What is your name?" via TTS, then auto-opens the mic to listen.
  Future<void> _autoAskName() async {
    final ok = await VoiceService.instance.init();
    if (!ok || !mounted) return;

    setState(() => _dictatingName = true);
    await VoiceService.instance.autoDictate(
      prompt: 'What is your name? Say your name now.',
      onResult: (text) {
        _nameCtrl.text = text;
        if (mounted) setState(() => _dictatingName = false);
        HapticFeedback.selectionClick();
        TtsService.instance.speak('Got it. $text.');
      },
      onTimeout: () {
        if (mounted) setState(() => _dictatingName = false);
        TtsService.instance.speak(
          'No answer heard. You can type your name or tap the microphone to try again.',
        );
      },
    );
  }

  /// Asks for caretaker info sequentially: name → relationship → phone.
  Future<void> _autoAskCaretaker() async {
    final ok = await VoiceService.instance.init();
    if (!ok || !mounted) return;

    // ── Caretaker name ──
    setState(() => _dictatingCaretaker = true);
    await VoiceService.instance.autoDictate(
      prompt: 'Who is your caretaker? Say their name now.',
      onResult: (text) {
        _caretakerNameCtrl.text = text;
        if (mounted) setState(() => _dictatingCaretaker = false);
        HapticFeedback.selectionClick();
      },
      onTimeout: () {
        if (mounted) setState(() => _dictatingCaretaker = false);
      },
    );

    if (!mounted) return;
    await Future.delayed(const Duration(milliseconds: 300));

    // ── Relationship ──
    setState(() => _dictatingRelationship = true);
    await VoiceService.instance.autoDictate(
      prompt: 'What is their relationship to you? '
          'For example: daughter, son, nurse, spouse.',
      onResult: (text) {
        _relationshipCtrl.text = text;
        if (mounted) setState(() => _dictatingRelationship = false);
        HapticFeedback.selectionClick();
      },
      onTimeout: () {
        if (mounted) setState(() => _dictatingRelationship = false);
      },
    );

    if (!mounted) return;
    await Future.delayed(const Duration(milliseconds: 300));

    // ── Phone number ──
    setState(() => _dictatingPhone = true);
    await VoiceService.instance.autoDictate(
      prompt: 'What is their phone number? Say the digits now.',
      onResult: (text) {
        _phoneCtrl.text = text;
        if (mounted) setState(() => _dictatingPhone = false);
        HapticFeedback.selectionClick();
        TtsService.instance.speak(
          'Got it. Please review the details and tap Finish Setup, '
          'or say "MedScan, finish" to complete.',
        );
      },
      onTimeout: () {
        if (mounted) setState(() => _dictatingPhone = false);
        TtsService.instance.speak(
          'You can type the phone number or tap the microphone to try again.',
        );
      },
    );
  }

  // ── Manual mic dictation (fallback — tap to re-try) ───────────────────────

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

    final ok = await VoiceService.instance.init();
    if (!ok) {
      setActive(false);
      if (mounted) setState(() {});
      await TtsService.instance.speak('Microphone not available.');
      return;
    }

    await VoiceService.instance.autoDictate(
      prompt: prompt,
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
                  : _page == 2
                      ? _CaretakerPage(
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
                        )
                      : _GuidebookPage(
                          key: const ValueKey('guidebook'),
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
            isDictating
                ? '🎙️  Listening… say your name now.'
                : 'MedScan will greet you by name.',
            style: AppTheme.bodyMedium.copyWith(
              fontSize: 16,
              color: isDictating ? AppTheme.accent : AppTheme.textSecondary,
            ),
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
    // Determine which field is currently listening.
    final anyListening =
        isDictatingCaretaker || isDictatingRelationship || isDictatingPhone;
    final listeningLabel = isDictatingCaretaker
        ? '🎙️  Listening for caretaker name…'
        : isDictatingRelationship
            ? '🎙️  Listening for relationship…'
            : isDictatingPhone
                ? '🎙️  Listening for phone number…'
                : null;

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
              anyListening && listeningLabel != null
                  ? listeningLabel
                  : 'This contact will be called in an emergency.',
              style: AppTheme.bodyMedium.copyWith(
                fontSize: 16,
                color: anyListening ? AppTheme.accent : AppTheme.textSecondary,
              ),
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

// ── Audio Guidebook page (STEP 3) ──────────────────────────────────────────────

class _GuidebookPage extends StatelessWidget {
  const _GuidebookPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 28),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          // Pulsing mic icon
          Container(
            width: 120,
            height: 120,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: AppTheme.accent.withValues(alpha: 0.15),
              border: Border.all(
                color: AppTheme.accent.withValues(alpha: 0.5),
                width: 3,
              ),
              boxShadow: [
                BoxShadow(
                  color: AppTheme.accent.withValues(alpha: 0.3),
                  blurRadius: 32,
                  spreadRadius: 4,
                ),
              ],
            ),
            child: const Icon(Icons.headset_rounded,
                color: AppTheme.accent, size: 60),
          ),
          const SizedBox(height: 32),
          Text(
            'Audio Guidebook',
            style: AppTheme.displayLarge.copyWith(fontSize: 32),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 16),
          Text(
            'Listen carefully. MedScan is teaching you\nhow to use it hands-free.',
            style: AppTheme.bodyMedium.copyWith(fontSize: 16),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 32),
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: AppTheme.darkCard,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppTheme.accent.withValues(alpha: 0.3)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _GuideItem(icon: Icons.mic_rounded, text: 'Say "MedScan" at any time'),
                const SizedBox(height: 12),
                _GuideItem(icon: Icons.qr_code_scanner_rounded, text: '"MedScan, start scanning"'),
                const SizedBox(height: 12),
                _GuideItem(icon: Icons.phone_rounded, text: '"MedScan, call for help"'),
                const SizedBox(height: 12),
                _GuideItem(icon: Icons.close_rounded, text: '"MedScan, finish" to close'),
              ],
            ),
          ),
          const SizedBox(height: 40),
          // Pulsing "Listening…" indicator
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 12,
                height: 12,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: AppTheme.success,
                  boxShadow: [
                    BoxShadow(
                      color: AppTheme.success.withValues(alpha: 0.6),
                      blurRadius: 8,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Text(
                'Listening for "MedScan, finish"…',
                style: AppTheme.bodyMedium.copyWith(
                  color: AppTheme.success,
                  fontSize: 14,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _GuideItem extends StatelessWidget {
  final IconData icon;
  final String text;
  const _GuideItem({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, color: AppTheme.accent, size: 20),
        const SizedBox(width: 12),
        Expanded(
          child: Text(text, style: AppTheme.bodyMedium.copyWith(fontSize: 15)),
        ),
      ],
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
