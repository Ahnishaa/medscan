import 'dart:convert';
import 'package:flutter/services.dart' show rootBundle;
import 'package:hive_flutter/hive_flutter.dart';
import 'package:path_provider/path_provider.dart';
import '../constants/app_constants.dart';
import '../../shared/models/medication.dart';

/// Initialises and manages all Hive boxes used by MedScan.
/// All data lives strictly on the device — no cloud sync, no network calls.
class HiveService {
  HiveService._();
  static final HiveService instance = HiveService._();

  bool _initialised = false;

  // ── Initialisation ────────────────────────────────────────────────────────────

  /// Opens all Hive boxes and seeds the MOH medication database on first launch.
  /// Must be called before [runApp].
  Future<void> init() async {
    if (_initialised) return;

    final appDocDir = await getApplicationDocumentsDirectory();
    await Hive.initFlutter(appDocDir.path);

    // Open all boxes concurrently.
    await Future.wait([
      Hive.openBox<Map>(AppConstants.medicationBoxName),
      Hive.openBox<Map>(AppConstants.scanHistoryBoxName),
      Hive.openBox(AppConstants.settingsBoxName),
      Hive.openBox(AppConstants.preferencesBoxName),
    ]);

    // Seed the medication DB from the bundled JSON asset on first launch.
    await _seedMedicationDatabaseIfEmpty();

    _initialised = true;
  }

  // ── Box accessors ─────────────────────────────────────────────────────────────

  /// Returns the medications box.
  Box<Map> get medicationBox => Hive.box<Map>(AppConstants.medicationBoxName);

  /// Returns the scan history box.
  Box<Map> get scanHistoryBox =>
      Hive.box<Map>(AppConstants.scanHistoryBoxName);

  /// Returns the app settings box.
  Box get settingsBox => Hive.box(AppConstants.settingsBoxName);

  /// Returns the user preferences box.
  Box get preferencesBox => Hive.box(AppConstants.preferencesBoxName);

  /// Safely closes all boxes (call on app dispose).
  Future<void> close() => Hive.close();

  // ── User Preferences ─────────────────────────────────────────────────────────

  /// TTS speech rate (0.2–1.0). Defaults to 0.5 if never set.
  double get ttsSpeechRate =>
      (preferencesBox.get(AppConstants.keyTtsSpeechRate) as double?) ??
      AppConstants.ttsRate;

  set ttsSpeechRate(double rate) =>
      preferencesBox.put(AppConstants.keyTtsSpeechRate, rate);

  /// Whether haptic feedback is enabled. Defaults to true if never set.
  bool get enableHaptics =>
      (preferencesBox.get(AppConstants.keyEnableHaptics) as bool?) ?? true;

  set enableHaptics(bool enabled) =>
      preferencesBox.put(AppConstants.keyEnableHaptics, enabled);

  /// Saved daily reminder hour (0–23). Returns null if no reminder is set.
  int? get reminderHour =>
      preferencesBox.get(AppConstants.keyReminderHour) as int?;

  set reminderHour(int? hour) {
    if (hour == null) {
      preferencesBox.delete(AppConstants.keyReminderHour);
    } else {
      preferencesBox.put(AppConstants.keyReminderHour, hour);
    }
  }

  /// Saved daily reminder minute (0–59). Returns null if no reminder is set.
  int? get reminderMinute =>
      preferencesBox.get(AppConstants.keyReminderMinute) as int?;

  set reminderMinute(int? minute) {
    if (minute == null) {
      preferencesBox.delete(AppConstants.keyReminderMinute);
    } else {
      preferencesBox.put(AppConstants.keyReminderMinute, minute);
    }
  }

  /// The user's saved 6-digit PIN. Returns null when no PIN has been saved
  /// (the auth screen falls back to the default '123456' in that case).
  String? get savedPin =>
      preferencesBox.get('medscan_pin') as String?;

  set savedPin(String? pin) {
    if (pin == null) {
      preferencesBox.delete('medscan_pin');
    } else {
      preferencesBox.put('medscan_pin', pin);
    }
  }

  /// The name of the last TTS voice selected by the user.
  /// Returns null when no explicit voice has been selected.
  String? get ttsVoiceName =>
      preferencesBox.get('medscan_tts_voice') as String?;

  set ttsVoiceName(String? name) {
    if (name == null) {
      preferencesBox.delete('medscan_tts_voice');
    } else {
      preferencesBox.put('medscan_tts_voice', name);
    }
  }

  // ── Onboarding ────────────────────────────────────────────────────────────────

  /// Whether the user has completed onboarding. False on first launch.
  bool get onboardingComplete =>
      (preferencesBox.get('medscan_onboarding_done') as bool?) ?? false;

  set onboardingComplete(bool done) =>
      preferencesBox.put('medscan_onboarding_done', done);

  /// User's display name entered during onboarding.
  String? get userName =>
      preferencesBox.get('medscan_user_name') as String?;

  set userName(String? name) {
    if (name == null) {
      preferencesBox.delete('medscan_user_name');
    } else {
      preferencesBox.put('medscan_user_name', name);
    }
  }

  /// Emergency caretaker phone number entered during onboarding.
  String? get caretakerPhone =>
      preferencesBox.get('medscan_caretaker_phone') as String?;

  set caretakerPhone(String? phone) {
    if (phone == null) {
      preferencesBox.delete('medscan_caretaker_phone');
    } else {
      preferencesBox.put('medscan_caretaker_phone', phone);
    }
  }

  /// Caretaker's display name (e.g. "Siti").
  String? get caretakerName =>
      preferencesBox.get('medscan_caretaker_name') as String?;

  set caretakerName(String? name) {
    if (name == null) {
      preferencesBox.delete('medscan_caretaker_name');
    } else {
      preferencesBox.put('medscan_caretaker_name', name);
    }
  }

  /// Caretaker's relationship to the user (e.g. "Daughter", "Nurse").
  String? get caretakerRelationship =>
      preferencesBox.get('medscan_caretaker_relationship') as String?;

  set caretakerRelationship(String? rel) {
    if (rel == null) {
      preferencesBox.delete('medscan_caretaker_relationship');
    } else {
      preferencesBox.put('medscan_caretaker_relationship', rel);
    }
  }



  // ── MOH Dataset Seeding ───────────────────────────────────────────────────────

  /// Seeds the local medication database from the bundled JSON asset.
  ///
  /// Runs only when the box is **empty** (first launch / after a reinstall).
  /// Uses [rootBundle] — no network call, 100% offline.
  ///
  /// Each medication is stored with its [Medication.id] as the Hive key so
  /// lookups are O(1) and duplicates are automatically prevented.
  Future<void> _seedMedicationDatabaseIfEmpty() async {
    if (medicationBox.isNotEmpty) {
      // Already seeded — nothing to do.
      return;
    }

    try {
      // Load the JSON asset from the app bundle (not from the internet).
      final jsonString = await rootBundle.loadString(
        'assets/data/moh_medications.json',
      );

      final Map<String, dynamic> jsonData =
          json.decode(jsonString) as Map<String, dynamic>;

      final List<dynamic> rawList =
          jsonData['medications'] as List<dynamic>;

      // Parse and write each entry into Hive.
      // Cast is required: Box<Map>.putAll() expects Map<dynamic, Map>.
      final entries = Map<String, Map>.fromEntries(
        rawList.map((raw) {
          final med = Medication.fromMap(raw as Map<dynamic, dynamic>);
          return MapEntry<String, Map>(med.id, med.toMap());
        }),
      );

      await medicationBox.putAll(entries);

      // ignore: avoid_print
      print('[HiveService] Seeded ${rawList.length} medications from MOH dataset.');
    } catch (e, stack) {
      // Seeding failure is non-fatal — the app works without the DB,
      // it just won't return medication matches.
      // ignore: avoid_print
      print('[HiveService] ERROR seeding medication database: $e\n$stack');
    }
  }

  // ── Medication accessors ──────────────────────────────────────────────────────

  /// Returns all medications stored in the local Hive database as typed objects.
  List<Medication> getAllMedications() {
    return medicationBox.values
        .map((map) => Medication.fromMap(map))
        .toList(growable: false);
  }

  /// Returns a single medication by its MOH ID, or `null` if not found.
  Medication? getMedicationById(String id) {
    final map = medicationBox.get(id);
    return map == null ? null : Medication.fromMap(map);
  }

  // ── Scan history ──────────────────────────────────────────────────────────────

  /// Saves a scan record to the history box.
  /// [key] should be a UUID to ensure uniqueness.
  Future<void> saveScanRecord(String key, Map<String, dynamic> record) =>
      scanHistoryBox.put(key, record);

  /// Returns all scan history entries sorted newest-first.
  List<Map> getScanHistory() {
    final entries = scanHistoryBox.values.toList();
    // Sort by scannedAt descending.
    entries.sort((a, b) {
      final aDate = DateTime.tryParse(a['scannedAt'] as String? ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0);
      final bDate = DateTime.tryParse(b['scannedAt'] as String? ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0);
      return bDate.compareTo(aDate);
    });
    return entries;
  }

  /// Clears all scan history.
  Future<void> clearScanHistory() => scanHistoryBox.clear();

  /// Generates a clean, human-readable text report of the full scan history.
  ///
  /// Returns a formatted string suitable for sharing via the native share sheet.
  /// If no records exist, returns an informative fallback message.
  String generateExportText() {
    final history = getScanHistory(); // already sorted newest-first

    if (history.isEmpty) {
      return 'No medications scanned yet.';
    }

    final buffer = StringBuffer();
    buffer.writeln('📋 MedScan — Medication History Report');
    buffer.writeln('Generated: ${_formatDate(DateTime.now())}');
    buffer.writeln('─' * 36);
    buffer.writeln();

    for (var i = 0; i < history.length; i++) {
      final record = history[i];
      final name =
          (record['matchedMedicationName'] as String?)?.trim().isNotEmpty == true
              ? record['matchedMedicationName'] as String
              : 'Unknown Medication';
      final scannedAt =
          DateTime.tryParse(record['scannedAt'] as String? ?? '') ??
              DateTime.now();
      final wasSuccessful = record['wasSuccessful'] as bool? ?? false;

      buffer.writeln('${i + 1}. $name');
      buffer.writeln('   Date    : ${_formatDate(scannedAt)}');
      buffer.writeln('   Time    : ${_formatTime(scannedAt)}');
      buffer.writeln('   Status  : ${wasSuccessful ? '✅ Identified' : '❌ Not identified'}');
      buffer.writeln();
    }

    buffer.writeln('─' * 36);
    buffer.writeln('Total scans: ${history.length}');
    buffer.writeln('Exported from MedScan (offline medication identifier)');

    return buffer.toString();
  }

  /// Formats a [DateTime] as DD/MM/YYYY.
  String _formatDate(DateTime dt) =>
      '${dt.day.toString().padLeft(2, '0')}/'
      '${dt.month.toString().padLeft(2, '0')}/'
      '${dt.year}';

  /// Formats a [DateTime] as HH:MM (24-hour).
  String _formatTime(DateTime dt) =>
      '${dt.hour.toString().padLeft(2, '0')}:'
      '${dt.minute.toString().padLeft(2, '0')}';
}
