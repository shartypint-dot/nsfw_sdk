import '../category.dart';

/// Flags two individually harmless words when they appear close together.
final class CombinationRule {
  /// Creates a rule: any of [first] within [maxDistance] words of any of
  /// [second] produces a finding.
  CombinationRule({
    required this.category,
    required this.first,
    required this.second,
    this.maxDistance = 5,
    this.score = 0.7,
  }) {
    if (maxDistance < 1) {
      throw ArgumentError.value(maxDistance, 'maxDistance', 'must be positive');
    }
    if (!(score >= 0 && score <= 1)) {
      throw ArgumentError.value(score, 'score', 'must be between 0 and 1');
    }
  }

  /// Category of the finding.
  final Category category;

  /// Words or phrases of the first group.
  final List<String> first;

  /// Words or phrases of the second group.
  final List<String> second;

  /// Largest number of word steps between the two.
  final int maxDistance;

  /// Score of the finding.
  final double score;
}
