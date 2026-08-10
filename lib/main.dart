import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'app.dart';
import 'core/services/hive_service.dart';
import 'core/services/notification_service.dart';
import 'core/services/tts_service.dart';

Future<void> main() async {
  // Ensure Flutter engine is initialised before any async operations.
  WidgetsFlutterBinding.ensureInitialized();

  // Lock orientation to portrait — important for OCR label alignment.
  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
  ]);

  // Set full-screen immersive mode for the camera UI.
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);

  // Initialise local database (Hive).
  await HiveService.instance.init();

  // Initialise TTS engine.
  await TtsService.instance.init();

  // Initialise local notification service (schedules daily reminders).
  await NotificationService.instance.init();

  // Announce app startup via TTS for accessibility.
  await TtsService.instance.speakIfIdle(
    'MedScan is ready. Please authenticate to continue.',
  );

  runApp(const MedScanApp());
}
