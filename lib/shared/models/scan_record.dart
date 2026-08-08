/// A single scan history record stored in Hive.
/// Each record captures what was scanned, when, and the result.
class ScanRecord {
  final String id;
  final String rawText;
  final String? matchedMedicationName;
  final DateTime scannedAt;
  final bool wasSuccessful;

  const ScanRecord({
    required this.id,
    required this.rawText,
    this.matchedMedicationName,
    required this.scannedAt,
    required this.wasSuccessful,
  });

  /// Converts to a Map for storage in Hive.
  Map<String, dynamic> toMap() => {
        'id': id,
        'rawText': rawText,
        'matchedMedicationName': matchedMedicationName,
        'scannedAt': scannedAt.toIso8601String(),
        'wasSuccessful': wasSuccessful,
      };

  /// Reconstructs a [ScanRecord] from a Hive Map.
  factory ScanRecord.fromMap(Map map) => ScanRecord(
        id: map['id'] as String,
        rawText: map['rawText'] as String,
        matchedMedicationName: map['matchedMedicationName'] as String?,
        scannedAt: DateTime.parse(map['scannedAt'] as String),
        wasSuccessful: map['wasSuccessful'] as bool,
      );
}
