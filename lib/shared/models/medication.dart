/// A medication record from the Ministry of Health (MOH) Malaysia dataset.
/// Loaded into Hive at first launch from the bundled JSON asset.
/// Never fetched from an external server — 100% offline.
class Medication {
  final String id;

  /// Primary display name, e.g. "Paracetamol 500mg".
  final String name;

  /// Active pharmaceutical ingredient, e.g. "Paracetamol".
  final String activeIngredient;

  /// Known brand / trade names, e.g. ["Panadol", "Uphamol"].
  final List<String> brandNames;

  /// Strength and unit, e.g. "500mg".
  final String dosage;

  /// Dosage form: tablet, capsule, syrup, etc.
  final String form;

  /// Manufacturer or originator.
  final String manufacturer;

  /// OCR-matchable search terms (lower-cased for fast matching).
  final List<String> keywords;

  /// Patient-facing dosing instructions read aloud via TTS.
  final String instructions;

  /// Common and serious side effects summary.
  final String sideEffects;

  /// Allergy trigger identifiers (drug class, ingredient).
  final List<String> allergyFlags;

  /// Safety warnings read aloud after instructions.
  final String warnings;

  /// Maximum recommended daily dose string, e.g. "4000mg".
  final String maxDailyDose;

  /// Whether this is a controlled substance.
  final bool controlled;

  const Medication({
    required this.id,
    required this.name,
    required this.activeIngredient,
    required this.brandNames,
    required this.dosage,
    required this.form,
    required this.manufacturer,
    required this.keywords,
    required this.instructions,
    required this.sideEffects,
    required this.allergyFlags,
    required this.warnings,
    required this.maxDailyDose,
    required this.controlled,
  });

  // ── Serialisation ────────────────────────────────────────────────────────────

  Map<String, dynamic> toMap() => {
        'id': id,
        'name': name,
        'active_ingredient': activeIngredient,
        'brand_names': brandNames,
        'dosage': dosage,
        'form': form,
        'manufacturer': manufacturer,
        'keywords': keywords,
        'instructions': instructions,
        'side_effects': sideEffects,
        'allergy_flags': allergyFlags,
        'warnings': warnings,
        'max_daily_dose': maxDailyDose,
        'controlled': controlled,
      };

  factory Medication.fromMap(Map<dynamic, dynamic> map) => Medication(
        id: map['id'] as String,
        name: map['name'] as String,
        activeIngredient: (map['active_ingredient'] ?? map['genericName'] ?? '') as String,
        brandNames: _toStringList(map['brand_names'] ?? map['brandNames']),
        dosage: map['dosage'] as String,
        form: map['form'] as String,
        manufacturer: map['manufacturer'] as String,
        keywords: _toStringList(map['keywords']),
        instructions: map['instructions'] as String,
        sideEffects: (map['side_effects'] ?? map['sideEffects'] ?? '') as String,
        allergyFlags: _toStringList(map['allergy_flags'] ?? map['allergyFlags']),
        warnings: map['warnings'] as String,
        maxDailyDose: (map['max_daily_dose'] ?? map['maxDailyDose'] ?? '') as String,
        controlled: (map['controlled'] as bool?) ?? false,
      );

  static List<String> _toStringList(dynamic value) {
    if (value == null) return const [];
    if (value is List) return List<String>.from(value);
    return const [];
  }

  /// Returns a TTS-friendly full announcement string.
  /// Reads: name → brand name → dosage → instructions → side effects → allergy flags → warnings.
  String toTtsAnnouncement() {
    final buffer = StringBuffer();
    buffer.write('$name identified. MOH Verified. ');
    if (brandNames.isNotEmpty) {
      buffer.write('Also known as ${brandNames.first}. ');
    }
    buffer.write('Dosage: $dosage. ');
    buffer.write('Instructions: $instructions. ');
    if (sideEffects.isNotEmpty) {
      buffer.write('Common side effects: $sideEffects. ');
    }
    if (allergyFlags.isNotEmpty) {
      buffer.write(
        'Allergy alert: This medication contains ${allergyFlags.join(", ")}. '
        'Do not take if you are allergic to these substances. ',
      );
    }
    if (warnings.isNotEmpty) {
      buffer.write('Warning: $warnings');
    }
    return buffer.toString();
  }

  @override
  String toString() => 'Medication($id, $name)';
}
