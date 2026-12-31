import 'package:nsfw_sdk_core/nsfw_sdk_core.dart';
import 'package:test/test.dart';

void main() {
  test('names the reason without repeating the content', () {
    final result = TextGuard.zeroTolerance().check('pornhub');
    expect(result.explain(), startsWith('Blocked'));
    expect(result.explain(), contains('\n- '));
    expect(result.explain(), isNot(contains('pornhub')));
  });

  test('gives the model score and the time', () {
    final result = ModerationResult(
      verdict: Verdict.block,
      findings: [
        Finding(
          category: Category.sexualExplicit,
          score: 0.99,
          source: FindingSource.model,
          timeRange: TimeRange(
            const Duration(seconds: 5),
            const Duration(seconds: 65),
          ),
        ),
      ],
    );
    expect(
      result.explain(ExplanationLanguage.romanUrdu),
      contains('model score 99/100, 0:05 se 1:05 tak'),
    );
  });

  test('a failed check is never reported as allowed', () {
    final text = ModerationResult.failure('no model').explain();
    expect(text, startsWith('Held'));
    expect(text, contains('could not be completed'));
  });
}
