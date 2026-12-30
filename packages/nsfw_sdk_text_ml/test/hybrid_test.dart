import 'package:nsfw_sdk_core/nsfw_sdk_core.dart';
import 'package:nsfw_sdk_text_ml/nsfw_sdk_text_ml.dart';
import 'package:test/test.dart';

class _Fake implements TextModel {
  _Fake(this.answer);
  final TextModelOutput Function(String text) answer;
  @override
  Future<TextModelOutput> score(String text) async => answer(text);
}

_Fake _scores(Map<Category, double> scores) =>
    _Fake((_) => TextModelOutput(scores));

void main() {
  test('the model adds what the rules miss', () async {
    final guard = HybridTextGuard(model: _scores({Category.harassment: 0.95}));
    final result = await guard.check('a sentence with no listed word');
    expect(result.verdict, Verdict.block);
    expect(result.findings.single.source, FindingSource.model);
    expect(result.error, isNull);
  });

  test('low scores are not reported', () async {
    final guard = HybridTextGuard(model: _scores({Category.harassment: 0.1}));
    final result = await guard.check('hello');
    expect(result.verdict, Verdict.allow);
    expect(result.findings, isEmpty);
  });

  test('the model cannot lower a rule finding', () async {
    final guard = HybridTextGuard(model: _scores({Category.profanity: 0}));
    final result = await guard.check('show me nudes');
    expect(result.verdict, isNot(Verdict.allow));
  });

  test('no model: rules only, and never allow', () async {
    final result = await HybridTextGuard().check('hello');
    expect(result.verdict, Verdict.review);
    expect(result.error?.message, contains('rules only'));
  });

  test('a failing model never gives allow', () async {
    final guard =
        HybridTextGuard(model: _Fake((_) => throw StateError('broken')));
    final result = await guard.check('hello');
    expect(result.verdict, Verdict.review);
    expect(result.error?.code, ScanErrorCode.failed);
  });

  test('a model score outside 0..1 counts as a failure', () async {
    final guard = HybridTextGuard(model: _scores({Category.profanity: 7}));
    expect((await guard.check('hello')).verdict, Verdict.review);
  });

  test('model sexual finding with a minor indicator blocks', () async {
    final guard = HybridTextGuard(
      rules: TextGuard(policy: Policy.permissive()),
      model: _scores({Category.sexualExplicit: 0.6}),
    );
    final result = await guard.check('zorble with a child');
    expect(result.verdict, Verdict.block);
    expect(
      result.findings.map((f) => f.category),
      contains(Category.minorSafety),
    );
  });

  test('truncated or very long input is never allow', () async {
    final cut = HybridTextGuard(
      model: _Fake((_) => const TextModelOutput({}, truncated: true)),
    );
    expect((await cut.check('hello')).verdict, Verdict.review);
    final guard = HybridTextGuard(model: _scores({}));
    expect((await guard.check('word ' * 3000)).verdict, Verdict.review);
  });

  test('chunks cover the whole text without splitting emoji', () {
    final text = 'a😀' * 200;
    var covered = 0;
    for (final (start, end) in HybridTextGuard.chunks(text)) {
      expect(start, lessThanOrEqualTo(covered));
      covered = end;
      final piece = text.substring(start, end);
      expect(String.fromCharCodes(piece.runes), piece);
      expect(piece.runes.any((r) => r >= 0xd800 && r <= 0xdfff), isFalse);
    }
    expect(covered, text.length);
  });
}
