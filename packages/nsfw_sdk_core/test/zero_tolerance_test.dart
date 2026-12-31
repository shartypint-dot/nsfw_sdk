import 'package:nsfw_sdk_core/nsfw_sdk_core.dart';
import 'package:test/test.dart';

void main() {
  final strict = TextGuard.zeroTolerance();

  test('blocks everyday words about sex, body, dancing and children', () {
    for (final text in [
      'sex',
      'nude',
      'pornhub',
      'his chest',
      'breasts',
      'private parts',
      'dancing video',
      'kids',
      'a teenager',
      'child abuse',
      '18+ only',
      'adult content',
      'd a n c e',
      'bachon ka naach',
    ]) {
      expect(strict.check(text).verdict, Verdict.block, reason: text);
    }
  });

  test('ordinary text passes', () {
    for (final text in ['good morning', 'we are 18 people', '18 + 5 = 23']) {
      expect(strict.check(text).verdict, Verdict.allow, reason: text);
    }
  });

  test('off by default, and the allow list still works', () {
    expect(TextGuard().check('my kids dance').verdict, Verdict.allow);
    final guard = TextGuard.zeroTolerance(allowList: ['chest pain']);
    expect(guard.check('chest pain').verdict, Verdict.allow);
  });
}
