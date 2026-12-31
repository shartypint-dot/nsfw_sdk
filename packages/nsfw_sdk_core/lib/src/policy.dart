import 'category.dart';
import 'finding.dart';
import 'json.dart';
import 'result.dart';

/// Score thresholds for one category. A `null` threshold never triggers.
final class CategoryRule {
  /// Creates a rule. Thresholds must be within 0..1 and [reviewAt] must not
  /// exceed [blockAt].
  CategoryRule({this.reviewAt, this.blockAt}) {
    for (final t in [reviewAt, blockAt]) {
      if (t != null && !(t >= 0 && t <= 1)) {
        throw ArgumentError.value(t, 'threshold', 'must be between 0 and 1');
      }
    }
    if (reviewAt != null && blockAt != null && reviewAt! > blockAt!) {
      throw ArgumentError('reviewAt must not be greater than blockAt');
    }
  }

  /// A rule that never triggers.
  CategoryRule.ignore() : this();

  /// Reads a rule written by [toJson].
  factory CategoryRule.fromJson(Map<String, Object?> json) => CategoryRule(
        reviewAt: read<num?>(json, 'reviewAt')?.toDouble(),
        blockAt: read<num?>(json, 'blockAt')?.toDouble(),
      );

  /// Lowest score that asks for review.
  final double? reviewAt;

  /// Lowest score that blocks.
  final double? blockAt;

  /// The verdict for a finding with this [score].
  Verdict verdictFor(double score) {
    if (blockAt != null && score >= blockAt!) return Verdict.block;
    if (reviewAt != null && score >= reviewAt!) return Verdict.review;
    return Verdict.allow;
  }

  /// JSON form of this rule.
  Map<String, Object?> toJson() => {'reviewAt': reviewAt, 'blockAt': blockAt};
}

/// Turns findings into a verdict.
///
/// `safe` and `minorSafety` cannot be configured: `safe` never triggers and
/// `minorSafety` always blocks.
final class Policy {
  /// A custom policy: [base] (moderate by default) with [rules] replacing
  /// its rules. Throws [ArgumentError] for `safe` or `minorSafety`.
  factory Policy({Map<Category, CategoryRule> rules = const {}, Policy? base}) {
    for (final category in rules.keys) {
      if (_fixed.contains(category)) {
        throw ArgumentError('${category.name} cannot be configured');
      }
    }
    return Policy._({...(base ?? Policy.moderate()).rules, ...rules});
  }

  /// Flags content early. For audiences that may include children.
  factory Policy.strict() => Policy._({
        Category.sexualExplicit: CategoryRule(reviewAt: 0.3, blockAt: 0.6),
        Category.sexualSuggestive: CategoryRule(reviewAt: 0.4, blockAt: 0.7),
        Category.nudityRequest: CategoryRule(reviewAt: 0.3, blockAt: 0.6),
        Category.profanity: CategoryRule(reviewAt: 0.4, blockAt: 0.8),
        Category.harassment: CategoryRule(reviewAt: 0.3, blockAt: 0.6),
        Category.restricted: CategoryRule(reviewAt: 0.5, blockAt: 0.9),
      });

  /// A balanced default.
  factory Policy.moderate() => Policy._({
        Category.sexualExplicit: CategoryRule(reviewAt: 0.5, blockAt: 0.8),
        Category.sexualSuggestive: CategoryRule(reviewAt: 0.6),
        Category.nudityRequest: CategoryRule(reviewAt: 0.5, blockAt: 0.8),
        Category.profanity: CategoryRule(reviewAt: 0.7),
        Category.harassment: CategoryRule(reviewAt: 0.5, blockAt: 0.85),
        Category.restricted: CategoryRule(reviewAt: 0.5, blockAt: 0.9),
      });

  /// Blocks on the slightest sign. Expect many harmless texts and pictures to
  /// be blocked. Use with `TextGuard(restrictedWords: true)`.
  factory Policy.zeroTolerance() => Policy._({
        for (final category in const [
          Category.sexualExplicit,
          Category.sexualSuggestive,
          Category.nudityRequest,
          Category.profanity,
          Category.harassment,
          Category.restricted,
        ])
          category: CategoryRule(reviewAt: 0.1, blockAt: 0.2),
      });

  /// Flags only strong matches.
  factory Policy.permissive() => Policy._({
        Category.sexualExplicit: CategoryRule(reviewAt: 0.7, blockAt: 0.9),
        Category.sexualSuggestive: CategoryRule(reviewAt: 0.85),
        Category.nudityRequest: CategoryRule(reviewAt: 0.7, blockAt: 0.9),
        Category.profanity: CategoryRule.ignore(),
        Category.harassment: CategoryRule(reviewAt: 0.75, blockAt: 0.95),
        Category.restricted: CategoryRule(reviewAt: 0.5, blockAt: 0.9),
      });

  /// Reads a policy written by [toJson]. Categories that are left out use the
  /// moderate rules. Throws [FormatException] for `safe` or `minorSafety`.
  factory Policy.fromJson(Map<String, Object?> json) {
    final rules = <Category, CategoryRule>{};
    for (final entry in json.entries) {
      final category = readEnum(Category.values, entry.key);
      if (_fixed.contains(category)) {
        throw FormatException('${category.name} cannot be configured');
      }
      rules[category] =
          CategoryRule.fromJson(read<Map<String, Object?>>(json, entry.key));
    }
    return Policy(rules: rules);
  }

  Policy._(Map<Category, CategoryRule> rules) : rules = Map.unmodifiable(rules);

  static const _fixed = {Category.safe, Category.minorSafety};

  /// The configurable rules. Cannot be modified.
  final Map<Category, CategoryRule> rules;

  /// The verdict for a single finding.
  Verdict verdictFor(Finding finding) => switch (finding.category) {
        Category.minorSafety => Verdict.block,
        Category.safe => Verdict.allow,
        final category =>
          rules[category]?.verdictFor(finding.score) ?? Verdict.review,
      };

  /// Builds a result from [findings]. The strictest finding wins. Pass [error]
  /// if the scan was incomplete; the verdict is then at least `review`.
  ModerationResult evaluate(Iterable<Finding> findings, {ScanError? error}) {
    final list = findings.toList();
    return ModerationResult(
      verdict: list.fold(
        Verdict.allow,
        (verdict, finding) => verdict.strictest(verdictFor(finding)),
      ),
      findings: list,
      error: error,
    );
  }

  /// JSON form of this policy.
  Map<String, Object?> toJson() => {
        for (final entry in rules.entries) entry.key.name: entry.value.toJson(),
      };
}
