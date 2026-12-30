import 'package:nsfw_sdk_core/src/text/matcher.dart';
import 'package:nsfw_sdk_core/src/text/normalizer.dart';
import 'package:test/test.dart';

List<String> words(String input) =>
    [for (final t in deobfuscatedTokens(fold(input))) t.text];

void main() {
  test('Unicode compatibility forms and case', () {
    expect(words('ＨＥＬＬＯ 𝐇𝐞𝐥𝐥𝐨 Ⓗello'), ['hello', 'hello', 'hello']);
  });

  test('accents, composed or decomposed', () {
    expect(words('Café Cafe\u0301'), ['cafe', 'cafe']);
  });

  test('Cyrillic short i is kept, yo becomes ye', () {
    expect(words('мой ёж'), words('мои\u0306 еж'));
    expect(words('мой'), isNot(words('мои')));
  });

  test('Arabic vowel marks, tatweel and letter variants', () {
    expect(words('مُحَمَّــد'), words('محمد'));
    expect(words('کی'), words('كي'));
  });

  test('digits of other scripts', () {
    expect(words('١٥ १५ ১৫'), ['15', '15', '15']);
  });

  test('invisible characters', () {
    expect(words('b\u200ba\u00add\u2060'), ['bad']);
  });

  test('look-alike letters only inside Latin words', () {
    expect(words('b\u0430d'), ['bad']); // Cyrillic a
    expect(words('сор'), ['сор']); // real Cyrillic is left alone
  });

  test('leetspeak', () {
    expect(words(r'b@d $3t 1t!'), ['bad', 'set', 'it']);
    expect(words('100'), ['100']);
  });

  test('separated letters', () {
    for (final input in ['s.e.x', 's e x', 's-e-x', 's_e_x', 's*e*x']) {
      expect(words(input), ['sex'], reason: input);
    }
    expect(words('a b'), ['a', 'b']);
    expect(words('s.e x'), ['s', 'e', 'x']);
  });

  test('repeated letters match, doubles stay distinct', () {
    Word word(String s) => Word(deobfuscatedTokens(fold(s)).single);
    expect(word('seeex').matches(word('sex')), isTrue);
    expect(word('asssss').matches(word('ass')), isTrue);
    expect(word('as').matches(word('ass')), isFalse);
    expect(word('ass').matches(word('as')), isFalse);
  });

  test('positions point into the original text', () {
    const input = '😀 ＢA\u200bD x';
    final token = deobfuscatedTokens(fold(input)).first;
    expect(input.substring(token.start, token.end), 'ＢA\u200bD');
    const spaced = 'say b.a.d now';
    final joined = deobfuscatedTokens(fold(spaced))[1];
    expect(spaced.substring(joined.start, joined.end), 'b.a.d');
  });
}
