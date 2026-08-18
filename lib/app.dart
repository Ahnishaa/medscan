import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'core/services/hive_service.dart';
import 'core/theme/app_theme.dart';
import 'features/auth/presentation/auth_screen.dart';
import 'features/auth/presentation/onboarding_screen.dart';
import 'features/history/presentation/dashboard_screen.dart';

/// Root application widget.
/// [ProviderScope] is placed here so all descendants can access Riverpod providers.
class MedScanApp extends StatelessWidget {
  const MedScanApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ProviderScope(
      child: MaterialApp(
        title: 'MedScan',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.darkTheme,
        home: const _AppGate(),
      ),
    );
  }
}

/// Top-level routing gate.
///
/// Decision order:
///   1. First launch → [OnboardingScreen]
///   2. Onboarding done, not authenticated → [AuthScreen]
///   3. Authenticated → [DashboardScreen]
class _AppGate extends StatefulWidget {
  const _AppGate();

  @override
  State<_AppGate> createState() => _AppGateState();
}

class _AppGateState extends State<_AppGate> {
  late bool _onboardingDone;
  bool _isAuthenticated = false;

  @override
  void initState() {
    super.initState();
    _onboardingDone = HiveService.instance.onboardingComplete;
  }

  @override
  Widget build(BuildContext context) {
    if (!_onboardingDone) {
      return OnboardingScreen(
        onComplete: () {
          setState(() => _onboardingDone = true);
        },
      );
    }

    return _isAuthenticated
        ? const DashboardScreen()
        : AuthScreen(
            onAuthenticated: () {
              setState(() => _isAuthenticated = true);
            },
          );
  }
}
