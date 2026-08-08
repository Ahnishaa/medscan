// MedScan widget smoke test.
// Verifies that the root app widget mounts without errors and that the
// AuthScreen (the initial gate) is displayed on first launch.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:medscan/app.dart';

void main() {
  testWidgets('MedScanApp mounts and shows auth gate', (WidgetTester tester) async {
    // Build the root app widget.
    await tester.pumpWidget(const MedScanApp());

    // The app should render without throwing.
    expect(find.byType(MaterialApp), findsOneWidget);

    // The initial screen is the auth gate — it should contain the app name.
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('MedScan'), findsWidgets);
  });
}
