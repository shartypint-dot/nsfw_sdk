import 'package:nsfw_sdk_core/nsfw_sdk_core.dart';

/// The outcome of `NsfwGuard.check`.
final class ModerationReport {
  /// Creates a report.
  ModerationReport(this.result, {Iterable<String> notes = const []})
      : notes = List.unmodifiable(notes);

  /// Verdict, findings and error.
  final ModerationResult result;

  /// What was and was not checked. Show these to whoever reviews content.
  final List<String> notes;

  /// What to do with the content.
  Verdict get verdict => result.verdict;

  /// Everything detected.
  List<Finding> get findings => result.findings;

  /// Set when the check was incomplete or impossible.
  ScanError? get error => result.error;

  /// JSON form. It holds no content.
  Map<String, Object?> toJson() => {...result.toJson(), 'notes': notes};
}
