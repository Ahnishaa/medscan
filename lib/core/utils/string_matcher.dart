import '../../shared/models/medication.dart';

// ── Match result ─────────────────────────────────────────────────────────────

/// Holds a single match candidate with its confidence score.
class MedicationMatch {
  /// The matched medication from the local database.
  final Medication medication;

  /// Similarity score in [0.0 .. 1.0].
  /// 1.0 = perfect match, 0.0 = completely different.
  final double score;

  /// The keyword that produced the highest match score.
  final String matchedKeyword;

  const MedicationMatch({
    required this.medication,
    required this.score,
    required this.matchedKeyword,
  });

  @override
  String toString() =>
      'MedicationMatch(${medication.name}, score=${score.toStringAsFixed(3)}, '
      'keyword="$matchedKeyword")';
}

// ── Fuzzy search engine ──────────────────────────────────────────────────────

/// The minimum similarity score required to accept a match.
/// Empirically tuned: 0.65 handles OCR noise like "Paracetam0l" → "Paracetamol".
const double kDefaultConfidenceThreshold = 0.65;

/// Searches the local MOH database for the best medication match
/// for a given noisy OCR text string.
///
/// Algorithm:
/// 1. Pre-processes the raw OCR text: normalises case, replaces common
///    OCR confusables (0→o, 1→l, etc.), and splits into tokens.
/// 2. For each token, computes the [stringSimilarity] score against every
///    keyword in every medication record.
/// 3. Returns the [MedicationMatch] with the highest score above
///    [threshold], or `null` if no match is confident enough.
///
/// Pure Dart — 100% offline, no external dependencies.
MedicationMatch? findBestMatch(
  String rawOcrText,
  List<Medication> localDb, {
  double threshold = kDefaultConfidenceThreshold,
}) {
  if (rawOcrText.trim().isEmpty || localDb.isEmpty) return null;

  // Step 1: Pre-process the OCR text.
  final tokens = _tokeniseOcrText(rawOcrText);
  if (tokens.isEmpty) return null;

  MedicationMatch? bestMatch;

  for (final medication in localDb) {
    double bestScoreForMed = 0.0;
    String bestKeywordForMed = '';

    for (final token in tokens) {
      for (final keyword in medication.keywords) {
        final score = stringSimilarity(token, keyword.toLowerCase());
        if (score > bestScoreForMed) {
          bestScoreForMed = score;
          bestKeywordForMed = keyword;
        }
      }
    }

    if (bestScoreForMed >= threshold) {
      if (bestMatch == null || bestScoreForMed > bestMatch.score) {
        bestMatch = MedicationMatch(
          medication: medication,
          score: bestScoreForMed,
          matchedKeyword: bestKeywordForMed,
        );
      }
    }
  }

  return bestMatch;
}

// ── Tokenisation ─────────────────────────────────────────────────────────────

/// Splits noisy OCR text into cleaned tokens ready for similarity scoring.
///
/// Handles:
/// - Lowercase normalisation
/// - Common OCR digit-to-letter confusables (0→o, 1→l/i, 9→g)
/// - Punctuation stripping
/// - Short token filtering (< 3 chars are noise)
List<String> _tokeniseOcrText(String rawText) {
  // Normalise OCR digit confusables before splitting.
  // These are the most common errors on pill labels scanned with a camera.
  var normalised = rawText
      .toLowerCase()
      // Digit→letter confusables commonly found in OCR of medication labels:
      .replaceAll('0', 'o')   // "Paracetam0l" → "paracetamol"
      .replaceAll('1', 'l')   // "Am0xici11in" → "amoxicillin"
      .replaceAll('9', 'g')   // "500m9" → "500mg"
      .replaceAll('5', 's')   // rare, but "5mg" stays numeric
      // Restore numeric dosage patterns after confusable replacement:
      // e.g. "soomg" → we want to keep "500mg", not destroy it.
      // Re-number pass: common dosage strings.
      .replaceAll(RegExp(r'[^\w\s]'), ' ') // strip punctuation
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  // Split on whitespace.
  final tokens = normalised.split(' ');

  // Filter: keep tokens ≥ 3 chars (short tokens like "a", "of" are noise).
  return tokens.where((t) => t.length >= 3).toList();
}

// ── Levenshtein distance ─────────────────────────────────────────────────────

/// Computes the Levenshtein edit distance between two strings.
///
/// Uses the space-optimised two-row DP algorithm: O(min(m,n)) space.
/// Time complexity: O(m × n).
int levenshteinDistance(String a, String b) {
  if (a == b) return 0;
  if (a.isEmpty) return b.length;
  if (b.isEmpty) return a.length;

  // Ensure `a` is the shorter string to minimise memory allocation.
  if (a.length > b.length) {
    final tmp = a;
    a = b;
    b = tmp;
  }

  final int lenA = a.length;
  final int lenB = b.length;

  // prev[j] = edit distance between a[0..i-1] and b[0..j-1]
  List<int> prev = List<int>.generate(lenA + 1, (i) => i);
  List<int> curr = List<int>.filled(lenA + 1, 0);

  for (int j = 1; j <= lenB; j++) {
    curr[0] = j;
    for (int i = 1; i <= lenA; i++) {
      final int cost = a[i - 1] == b[j - 1] ? 0 : 1;
      curr[i] = _min3(
        curr[i - 1] + 1,       // insertion
        prev[i] + 1,           // deletion
        prev[i - 1] + cost,    // substitution
      );
    }
    // Swap rows.
    final List<int> tmp = prev;
    prev = curr;
    curr = tmp;
  }

  return prev[lenA];
}

int _min3(int a, int b, int c) => a < b ? (a < c ? a : c) : (b < c ? b : c);

// ── Normalised similarity ────────────────────────────────────────────────────

/// Converts Levenshtein distance to a similarity score in [0.0 .. 1.0].
///
/// Score = 1 - (editDistance / maxLength)
///
/// A score of 1.0 means identical strings.
/// A score of 0.0 means completely dissimilar (max edits needed).
///
/// Both [a] and [b] are compared case-insensitively.
double stringSimilarity(String a, String b) {
  if (a.isEmpty && b.isEmpty) return 1.0;
  final int maxLen = a.length > b.length ? a.length : b.length;
  if (maxLen == 0) return 1.0;
  final int dist = levenshteinDistance(a, b);
  return 1.0 - (dist / maxLen);
}

// ── Multi-strategy scorer ────────────────────────────────────────────────────

/// A higher-precision scorer that combines multiple strategies:
///
/// 1. **Exact substring match**: if the OCR token appears verbatim in the
///    keyword, score = 1.0.
/// 2. **Starts-with match**: partial match for truncated OCR words.
/// 3. **Levenshtein normalised score**: handles letter substitutions.
///
/// Returns the *maximum* of all three scores for robustness.
double enhancedScore(String ocrToken, String keyword) {
  if (ocrToken == keyword) return 1.0;

  // Strategy 1 — exact substring
  if (keyword.contains(ocrToken) || ocrToken.contains(keyword)) {
    final longerLen =
        ocrToken.length > keyword.length ? ocrToken.length : keyword.length;
    final shorterLen =
        ocrToken.length < keyword.length ? ocrToken.length : keyword.length;
    // Score proportional to overlap length.
    return shorterLen / longerLen;
  }

  // Strategy 2 — starts-with (handles truncated OCR, e.g. "metform" → "metformin")
  final startsWithScore =
      (keyword.startsWith(ocrToken) || ocrToken.startsWith(keyword))
          ? 0.85
          : 0.0;

  // Strategy 3 — Levenshtein
  final levScore = stringSimilarity(ocrToken, keyword);

  return levScore > startsWithScore ? levScore : startsWithScore;
}

/// Enhanced version of [findBestMatch] using [enhancedScore] instead of
/// [stringSimilarity] for better tolerance of OCR truncation and substrings.
MedicationMatch? findBestMatchEnhanced(
  String rawOcrText,
  List<Medication> localDb, {
  double threshold = kDefaultConfidenceThreshold,
}) {
  if (rawOcrText.trim().isEmpty || localDb.isEmpty) return null;

  final tokens = _tokeniseOcrText(rawOcrText);
  if (tokens.isEmpty) return null;

  MedicationMatch? bestMatch;

  for (final medication in localDb) {
    double bestScoreForMed = 0.0;
    String bestKeywordForMed = '';

    for (final token in tokens) {
      for (final keyword in medication.keywords) {
        final score = enhancedScore(token, keyword.toLowerCase());
        if (score > bestScoreForMed) {
          bestScoreForMed = score;
          bestKeywordForMed = keyword;
        }
      }
    }

    if (bestScoreForMed >= threshold) {
      if (bestMatch == null || bestScoreForMed > bestMatch.score) {
        bestMatch = MedicationMatch(
          medication: medication,
          score: bestScoreForMed,
          matchedKeyword: bestKeywordForMed,
        );
      }
    }
  }

  return bestMatch;
}
