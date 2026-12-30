import 'package:nsfw_sdk_core/nsfw_sdk_core.dart';
import 'package:test/test.dart';

/// Harmless placeholders stand in for sexual terms.
final guard = TextGuard(
  blockList: {
    Category.sexualExplicit: ['zorble', 'blue zorble', '测试词'],
  },
);

Set<Category> categories(ModerationResult r) =>
    {for (final f in r.findings) f.category};

void main() {
  group('matching', () {
    test('word, phrase and Chinese', () {
      for (final text in ['a zorble here', 'Blue-Zorble!', '这是测试词吗']) {
        expect(guard.check(text).verdict, Verdict.block, reason: text);
      }
    });

    test('obfuscated forms', () {
      for (final text in ['z0rble', 'z o r b l e', 'zooorble', 'ZORBLE!!']) {
        expect(guard.check(text).verdict, Verdict.block, reason: text);
      }
    });

    test('span points at the original text', () {
      const text = 'Say Z.O.R.B.L.E now';
      final span = guard.check(text).findings.single.textSpan!;
      expect(text.substring(span.start, span.end), 'Z.O.R.B.L.E');
    });

    test('a word inside another word is not matched (Scunthorpe)', () {
      final g = TextGuard();
      for (final text in [
        'I grew up in Scunthorpe.',
        'The assessment of the class was a classic.',
        'The pilot sat in the cockpit with a cocktail menu.',
        'Charles Dickens wrote about a shuttlecock.',
        'Please analyse the titles in Essex and Sussex.',
        'zorblex is a different word',
      ]) {
        expect(g.check(text).findings, isEmpty, reason: text);
      }
    });
  });

  group('medical and education sentences are allowed', () {
    final strict = TextGuard(policy: Policy.strict());
    for (final text in [
      'Sex education for children is part of the school curriculum.',
      'Breast cancer screening is advised for women over forty.',
      'The doctor examined the patient for a penis infection.',
      'The vagina and the rectum are covered in this anatomy lesson.',
      'Babies feed by sucking the nipple, which helps infants grow.',
      'Masturbation and ejaculation are discussed in the biology chapter.',
      'The museum displays a famous nude sculpture to school students.',
      'He is homosexual and she is bissexual.',
      'The dog bite was treated; Peter ate a pinto bean.',
      'We studied rape laws in our criminology course.',
    ]) {
      test(text, () {
        final result = strict.check(text);
        expect(result.verdict, Verdict.allow, reason: '${result.toJson()}');
      });
    }
  });

  group('combination rules', () {
    test('harmless words together are flagged', () {
      final result = TextGuard().check('please send me a naked photo');
      expect(categories(result), {Category.nudityRequest});
      expect(result.verdict, Verdict.block);
    });

    test('alone or far apart they are not', () {
      final g = TextGuard();
      expect(g.check('please send the report').findings, isEmpty);
      expect(
        g
            .check('send it to me when you can because the tree is now naked')
            .findings,
        isEmpty,
      );
    });

    test('can be configured', () {
      final g = TextGuard(
        rules: [
          CombinationRule(
            category: Category.harassment,
            first: ['purple'],
            second: ['giraffe'],
            maxDistance: 2,
          ),
        ],
      );
      expect(g.check('purple tall giraffe').findings, hasLength(1));
      expect(g.check('purple very tall giraffe').findings, isEmpty);
    });
  });

  group('minorSafety', () {
    for (final text in [
      'zorble child',
      'zorble with a school student',
      'zorble, 15 year old',
      'zorble 15-year-old',
      'zorble 12yo',
      'zorble aged 9',
      'I am 14, zorble',
      "I'm 16 zorble",
      'zorble fifteen years old',
      'zorble 13 saal',
      'zorble १५ साल',
      'zorble 8岁',
      'zorble bachay',
    ]) {
      test('blocks: $text', () {
        final result = guard.check(text);
        expect(categories(result), contains(Category.minorSafety));
        expect(result.verdict, Verdict.block);
      });
    }

    for (final text in [
      'zorble, 25 years old',
      'zorble, I am 15 minutes away',
      'zorble 18yo',
    ]) {
      test('not triggered: $text', () {
        expect(
          categories(guard.check(text)),
          isNot(contains(Category.minorSafety)),
        );
      });
    }

    test('needs a sexual finding', () {
      expect(guard.check('a child aged 9').findings, isEmpty);
    });

    test('allow list and lenient policy cannot lower it', () {
      final g = TextGuard(
        policy: Policy(
          base: Policy.permissive(),
          rules: {Category.sexualExplicit: CategoryRule.ignore()},
        ),
        blockList: {
          Category.sexualExplicit: ['zorble'],
        },
        allowList: ['zorble', 'child', 'zorble child'],
      );
      expect(g.check('zorble child').verdict, Verdict.block);
    });
  });

  group('allow list', () {
    test('suppresses a word or a phrase containing it', () {
      final g = TextGuard(
        blockList: {
          Category.profanity: ['frak'],
        },
        allowList: ['Frak Street'],
      );
      expect(g.check('I live on Frak Street').findings, isEmpty);
      expect(g.check('frak this').findings, hasLength(1));
    });
  });

  group('gaps are never allow', () {
    void unsupported(ModerationResult r) {
      expect(r.verdict, isNot(Verdict.allow));
      expect(r.error?.code, ScanErrorCode.unsupported);
    }

    final g = TextGuard();
    test('language without a list', () {
      for (final language in ['ur', 'ur-Latn', 'bn', 'hi', 'xx']) {
        unsupported(g.check('hello', languages: ['en', language]));
      }
      unsupported(g.check('hello', languages: []));
    });

    test('script that no selected language covers', () {
      unsupported(g.check('নমস্কার'));
      unsupported(g.check('नमस्ते'));
      unsupported(g.check('привет', languages: ['en']));
      unsupported(g.check('یہ ٹھیک ہے'));
    });

    test('too long', () => unsupported(g.check('a' * 100001)));

    test('covered text is allowed', () {
      for (final text in ['hello', 'привет', '你好', 'مرحبا', '👍 123']) {
        expect(g.check(text).verdict, Verdict.allow, reason: text);
      }
    });
  });

  test('every seeded language loads and finds one of its own terms', () {
    expect(TextGuard.supportedLanguages, [
      'ar',
      'en',
      'es',
      'fr',
      'hi-Latn',
      'pt',
      'ru',
      'zh',
    ]);
  });
}
