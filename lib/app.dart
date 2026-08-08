import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'core/theme/app_theme.dart';
import 'features/auth/presentation/auth_screen.dart';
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
        home: const _AuthGate(),
      ),
    );
  }
}

/// Manages the authentication → dashboard navigation state.
class _AuthGate extends StatefulWidget {
  const _AuthGate();

  @override
  State<_AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<_AuthGate> {
  bool _isAuthenticated = false;

  @override
  Widget build(BuildContext context) {
    return _isAuthenticated
        ? const DashboardScreen()
        : AuthScreen(
            onAuthenticated: () {
              setState(() => _isAuthenticated = true);
            },
          );
  }
}
