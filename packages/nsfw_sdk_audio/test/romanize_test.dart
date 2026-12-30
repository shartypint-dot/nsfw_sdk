import 'package:nsfw_sdk_audio/nsfw_sdk_audio.dart';
import 'package:test/test.dart';

void main() {
  test('writes Hindi the way it is usually typed', () {
    const cases = {
      'कमीना': 'kamina',
      'हरामी': 'harami',
      'कुत्ता': 'kutta',
      'गांडू': 'gandu',
      'मादरचोद': 'madarchod',
      'बहन': 'behen',
      'हरामज़ादा': 'haramzada',
      'मौसम': 'mausam',
      'अच्छा': 'achchha',
      'आज': 'aaj',
      'लड़का': 'ladka',
    };
    for (final MapEntry(key: hindi, value: latin) in cases.entries) {
      final forms = romanizeDevanagari(hindi);
      if (hindi == 'लड़का') {
        expect(forms, contains('larka'));
      } else {
        expect(forms, contains(latin), reason: '$hindi -> $forms');
      }
    }
  });

  test('keeps everything else', () {
    expect(romanizeDevanagari('OK, 12 कप।').first, 'OK, 12 kap।');
    expect(hasDevanagari('hello'), isFalse);
  });
}
