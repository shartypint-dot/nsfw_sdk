import 'package:nsfw_sdk_core/nsfw_sdk_core.dart';

import 'text_model.dart';

/// Runs the rules first, then lets a model add findings.
///
/// The model can only add to what the rules found. If it is missing or fails,
/// the rule findings are returned with an error, so the verdict is at least
/// `review`.
final class HybridTextGuard {
  /// Creates a guard. Pass no [model] while it is not available yet.
  HybridTextGuard({TextGuard? rules, this.model, this.minScore = 0.3})
      : rules = rules ?? TextGuard();

  /// Characters per piece given to the model.
  static const chunkSize = 120;

  /// Characters shared by neighbouring pieces.
  static const chunkOverlap = 30;

  /// Longer texts are only partly read by the model.
  static const maxChunks = 100;

  /// A sexual score this high counts towards `minorSafety`.
  static const minorThreshold = 0.5;

  /// The rule engine. Its policy also judges the model findings.
  final TextGuard rules;

  /// The classifier, if loaded.
  final TextModel? model;

  /// Model scores below this are not reported.
  final double minScore;

  static const _sexual = {
    Category.sexualExplicit,
    Category.sexualSuggestive,
    Category.nudityRequest,
  };

  /// Checks [text]. Never throws.
  Future<ModerationResult> check(String text, {List<String>? languages}) async {
    final base = rules.check(text, languages: languages);
    // Too long for the rules: do not spend time on the model either.
    if (text.length > TextGuard.maxLength) return base;
    final classifier = model;
    if (classifier == null) {
      return _withError(base, 'text model not loaded; rules only');
    }
    try {
      return await _check(classifier, text, base);
    } catch (_) {
      // The exception is not included: it could quote the text.
      return _withError(base, 'text model failed; rules only');
    }
  }

  ModerationResult _withError(ModerationResult base, String message) =>
      rules.policy.evaluate(
        base.findings,
        error: base.error ?? ScanError(ScanErrorCode.failed, message),
      );

  Future<ModerationResult> _check(
    TextModel classifier,
    String text,
    ModerationResult base,
  ) async {
    final found = <Finding>[];
    var sexual = base.findings.any((f) => _sexual.contains(f.category));
    var partial = false;
    var count = 0;
    for (final (start, end) in chunks(text)) {
      if (count++ == maxChunks) {
        partial = true;
        break;
      }
      final output = await classifier.score(text.substring(start, end));
      partial = partial || output.truncated;
      for (final entry in output.scores.entries) {
        if (entry.key == Category.safe) continue;
        if (_sexual.contains(entry.key) && entry.value >= minorThreshold) {
          sexual = true;
        }
        if (entry.value < minScore && entry.key != Category.minorSafety) {
          continue;
        }
        found.add(
          Finding(
            category: entry.key,
            score: entry.value,
            source: FindingSource.model,
            textSpan: TextSpan(start, end),
          ),
        );
      }
    }
    final ruledMinor =
        base.findings.any((f) => f.category == Category.minorSafety);
    if (sexual && !ruledMinor) {
      for (final span in rules.minorIndicators(text)) {
        found.add(
          Finding(
            category: Category.minorSafety,
            score: 1,
            source: FindingSource.rule,
            textSpan: span,
          ),
        );
      }
    }
    return rules.policy.evaluate(
      [...base.findings, ...found],
      error: base.error ??
          (partial
              ? const ScanError(
                  ScanErrorCode.unsupported,
                  'text too long for the model to read completely',
                )
              : null),
    );
  }

  /// Overlapping ranges covering [text], never splitting a surrogate pair.
  static Iterable<(int, int)> chunks(String text) sync* {
    if (text.trim().isEmpty) return;
    bool splits(int i) =>
        i > 0 && i < text.length && (text.codeUnitAt(i) & 0xfc00) == 0xdc00;
    var start = 0;
    while (true) {
      var end = start + chunkSize;
      if (end >= text.length) {
        yield (start, text.length);
        return;
      }
      if (splits(end)) end--;
      yield (start, end);
      start = end - chunkOverlap;
      if (splits(start)) start--;
    }
  }
}
