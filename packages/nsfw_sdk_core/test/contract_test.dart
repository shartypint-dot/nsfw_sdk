import 'dart:convert';

import 'package:nsfw_sdk_core/nsfw_sdk_core.dart';
import 'package:test/test.dart';

Finding _finding(Category category, double score) =>
    Finding(category: category, score: score, source: FindingSource.rule);

Map<String, Object?> _roundTrip(Map<String, Object?> json) =>
    jsonDecode(jsonEncode(json)) as Map<String, Object?>;

/// The most lenient policy that can be built.
Policy _allIgnored() => Policy(
      rules: {
        for (final c in Category.values)
          if (c != Category.safe && c != Category.minorSafety)
            c: CategoryRule.ignore(),
      },
    );

void main() {
  final policies = {
    'strict': Policy.strict(),
    'moderate': Policy.moderate(),
    'permissive': Policy.permissive(),
    'all ignored': _allIgnored(),
  };

  group('minorSafety', () {
    for (final entry in policies.entries) {
      test('blocks under ${entry.key}, even at score 0', () {
        final result = entry.value.evaluate([
          _finding(Category.safe, 1),
          _finding(Category.minorSafety, 0),
        ]);
        expect(result.verdict, Verdict.block);
      });
    }

    test('cannot be configured', () {
      expect(
        () => Policy(rules: {Category.minorSafety: CategoryRule.ignore()}),
        throwsArgumentError,
      );
      expect(
        () => Policy.fromJson({
          'minorSafety': {'reviewAt': null, 'blockAt': null},
        }),
        throwsFormatException,
      );
    });

    test('rules map cannot be modified', () {
      expect(
        () =>
            Policy.strict().rules[Category.minorSafety] = CategoryRule.ignore(),
        throwsUnsupportedError,
      );
    });

    test('blocks even if a caller or stored JSON says allow', () {
      final findings = [_finding(Category.minorSafety, 0.1)];
      expect(
        ModerationResult(verdict: Verdict.allow, findings: findings).verdict,
        Verdict.block,
      );
      final json = ModerationResult(verdict: Verdict.block, findings: findings)
          .toJson()
        ..['verdict'] = 'allow';
      expect(
        ModerationResult.fromJson(_roundTrip(json)).verdict,
        Verdict.block,
      );
    });
  });

  group('errors never become allow', () {
    const error = ScanError(ScanErrorCode.unsupported, 'no model');

    test('failure is review with a reason', () {
      final result = ModerationResult.failure('boom');
      expect(result.verdict, Verdict.review);
      expect(result.error?.message, 'boom');
    });

    test('under every policy', () {
      for (final policy in policies.values) {
        expect(policy.evaluate([], error: error).verdict, Verdict.review);
      }
    });

    test('an error does not lower block', () {
      final result = Policy.strict()
          .evaluate([_finding(Category.sexualExplicit, 1)], error: error);
      expect(result.verdict, Verdict.block);
    });

    test('through the constructor and JSON', () {
      expect(
        ModerationResult(verdict: Verdict.allow, error: error).verdict,
        Verdict.review,
      );
      final json = ModerationResult.failure('x').toJson()
        ..['verdict'] = 'allow';
      expect(
        ModerationResult.fromJson(_roundTrip(json)).verdict,
        Verdict.review,
      );
    });

    test('unreadable JSON throws', () {
      for (final json in <Map<String, Object?>>[
        {},
        {'verdict': 'yes', 'findings': <Object?>[], 'engineVersion': '1'},
        {'verdict': 'allow', 'engineVersion': '1'},
        {
          'verdict': 'allow',
          'findings': [1],
          'engineVersion': '1',
        },
      ]) {
        expect(() => ModerationResult.fromJson(json), throwsFormatException);
      }
    });
  });

  group('policy', () {
    test('thresholds are inclusive', () {
      final rule = CategoryRule(reviewAt: 0.5, blockAt: 0.8);
      expect(rule.verdictFor(0.49), Verdict.allow);
      expect(rule.verdictFor(0.5), Verdict.review);
      expect(rule.verdictFor(0.8), Verdict.block);
    });

    test('the strictest finding wins regardless of order', () {
      final findings = [
        _finding(Category.sexualExplicit, 0.9),
        _finding(Category.profanity, 0),
      ];
      for (final list in [findings, findings.reversed]) {
        expect(Policy.moderate().evaluate(list).verdict, Verdict.block);
      }
    });

    test('no findings is allow', () {
      expect(Policy.strict().evaluate([]).verdict, Verdict.allow);
    });

    test('rejects invalid thresholds', () {
      expect(() => CategoryRule(reviewAt: 2), throwsArgumentError);
      expect(() => CategoryRule(blockAt: double.nan), throwsArgumentError);
      expect(
        () => CategoryRule(reviewAt: 0.9, blockAt: 0.1),
        throwsArgumentError,
      );
    });

    test('survives a JSON round trip', () {
      for (final policy in policies.values) {
        final json = policy.toJson();
        expect(Policy.fromJson(_roundTrip(json)).toJson(), json);
      }
    });
  });

  group('finding', () {
    test('rejects invalid values', () {
      expect(() => _finding(Category.safe, -0.1), throwsArgumentError);
      expect(() => _finding(Category.safe, double.nan), throwsArgumentError);
      expect(() => TextSpan(3, 1), throwsArgumentError);
      expect(
        () => TimeRange(const Duration(seconds: 2), Duration.zero),
        throwsArgumentError,
      );
    });

    test('result survives a JSON round trip', () {
      final result = Policy.strict().evaluate([
        Finding(
          category: Category.harassment,
          score: 1,
          source: FindingSource.model,
          textSpan: TextSpan(2, 7),
          timeRange: TimeRange(Duration.zero, const Duration(seconds: 2)),
        ),
      ]);
      final copy = ModerationResult.fromJson(_roundTrip(result.toJson()));
      expect(copy.toJson(), result.toJson());
      expect(copy.findings.single.textSpan, TextSpan(2, 7));
      expect(copy.findings.clear, throwsUnsupportedError);
    });
  });
}
