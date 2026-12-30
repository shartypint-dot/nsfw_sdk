import 'category.dart';
import 'finding.dart';
import 'json.dart';
import 'version.dart' as version;

/// Why a scan could not be completed.
enum ScanErrorCode {
  /// The scan started but did not finish successfully.
  failed,

  /// This content or platform is not supported.
  unsupported,
}

/// A failed or unsupported scan.
final class ScanError {
  /// Creates an error. [message] must not contain user content.
  const ScanError(this.code, this.message);

  /// Reads an error written by [toJson].
  factory ScanError.fromJson(Map<String, Object?> json) => ScanError(
        readEnum(ScanErrorCode.values, json['code']),
        read<String>(json, 'message'),
      );

  /// The kind of problem.
  final ScanErrorCode code;

  /// A short explanation for developers.
  final String message;

  /// JSON form of this error.
  Map<String, Object?> toJson() => {'code': code.name, 'message': message};
}

/// The outcome of checking one piece of content.
///
/// Every way of creating a result enforces two rules: a `minorSafety` finding
/// blocks, and a result with an [error] is never [Verdict.allow].
final class ModerationResult {
  /// Creates a result. [verdict] is raised if the safety rules require it,
  /// and is never lowered. Most code should use `Policy.evaluate` instead.
  factory ModerationResult({
    required Verdict verdict,
    Iterable<Finding> findings = const [],
    ScanError? error,
    String? engineVersion,
  }) {
    final list = List<Finding>.unmodifiable(findings);
    var enforced = verdict;
    if (error != null) enforced = enforced.strictest(Verdict.review);
    if (list.any((f) => f.category == Category.minorSafety)) {
      enforced = Verdict.block;
    }
    return ModerationResult._(
      enforced,
      list,
      error,
      engineVersion ?? version.engineVersion,
    );
  }

  /// The result of a scan that could not run: `review` with a reason.
  factory ModerationResult.failure(
    String message, {
    ScanErrorCode code = ScanErrorCode.failed,
  }) =>
      ModerationResult(
        verdict: Verdict.review,
        error: ScanError(code, message),
      );

  /// Reads a result written by [toJson]. Throws [FormatException] on input
  /// that cannot be understood; treat that as a failed scan, not as `allow`.
  factory ModerationResult.fromJson(Map<String, Object?> json) {
    final error = read<Map<String, Object?>?>(json, 'error');
    return ModerationResult(
      verdict: readEnum(Verdict.values, json['verdict']),
      findings: read<List<Object?>>(json, 'findings').map((item) {
        if (item is Map<String, Object?>) return Finding.fromJson(item);
        throw const FormatException('Expected a finding object');
      }),
      error: error == null ? null : ScanError.fromJson(error),
      engineVersion: read<String>(json, 'engineVersion'),
    );
  }

  const ModerationResult._(
    this.verdict,
    this.findings,
    this.error,
    this.engineVersion,
  );

  /// What to do with the content.
  final Verdict verdict;

  /// Everything detected. Cannot be modified.
  final List<Finding> findings;

  /// Set when the scan was incomplete or impossible.
  final ScanError? error;

  /// Version of the engine that produced this result.
  final String engineVersion;

  /// JSON form of this result.
  Map<String, Object?> toJson() => {
        'verdict': verdict.name,
        'findings': [for (final f in findings) f.toJson()],
        if (error != null) 'error': error!.toJson(),
        'engineVersion': engineVersion,
      };
}
