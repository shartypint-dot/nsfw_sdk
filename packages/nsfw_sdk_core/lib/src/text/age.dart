import 'normalizer.dart';

const _numberWords = {
  'one': 1, 'two': 2, 'three': 3, 'four': 4, 'five': 5, 'six': 6, //
  'seven': 7, 'eight': 8, 'nine': 9, 'ten': 10, 'eleven': 11, 'twelve': 12,
  'thirteen': 13, 'fourteen': 14, 'fifteen': 15, 'sixteen': 16,
  'seventeen': 17,
};

/// "year" words that need "old" after them.
const _englishUnits = {'year', 'years', 'yr', 'yrs'};

/// Words that on their own follow an age. Accents are already removed.
const _ageUnits = [
  'yo', 'yearold', 'anos', 'ans', 'saal', 'sal', 'лет', 'года', //
  'साल', 'वर्ष', 'বছর', 'سال', 'سنه', 'عام', 'عاما', '岁', '歲',
];

/// Words that show "I am 15 ..." is not about age.
const _notAge = {
  'minute', 'minutes', 'min', 'mins', 'hour', 'hours', 'day', 'days', //
  'week', 'weeks', 'km', 'kms', 'mile', 'miles', 'percent', 'dollars',
};

/// Ranges of [tokens] (from [plainTokens]) that state an age under 18.
Iterable<({int start, int end})> findMinorAges(List<Token> tokens) sync* {
  final words = [for (final t in tokens) t.text];
  final units = {for (final u in _ageUnits) Token(fold(u)).text};
  String at(int i) => i >= 0 && i < words.length ? words[i] : '';
  bool minor(int? n) => n != null && n >= 1 && n <= 17;
  final attached = RegExp(r'^(\d{1,2})(yo|yr|yrs|yearold)$');

  for (var i = 0; i < words.length; i++) {
    final joined = attached.firstMatch(words[i]);
    if (joined != null && minor(int.parse(joined[1]!))) {
      yield (start: tokens[i].start, end: tokens[i].end);
      continue;
    }
    final number = int.tryParse(words[i]) ?? _numberWords[words[i]];
    if (!minor(number)) continue;

    int? first;
    var last = i;
    if (_englishUnits.contains(at(i + 1)) && at(i + 2) == 'old') {
      first = i;
      last = i + 2;
    } else if (units.contains(at(i + 1))) {
      first = i;
      last = i + 1;
    } else if (at(i + 1) == 'y' && at(i + 2) == 'o') {
      first = i;
      last = i + 2;
    } else if (at(i - 1) == 'aged' ||
        at(i - 1) == 'age' ||
        (at(i - 1) == 'of' && at(i - 2) == 'age')) {
      first = i - 1;
    } else if (!_notAge.contains(at(i + 1)) &&
        (at(i - 1) == 'im' ||
            (at(i - 1) == 'm' && at(i - 2) == 'i') ||
            (at(i - 1) == 'am' && at(i - 2) == 'i'))) {
      first = i - 1;
    }
    if (first != null) {
      yield (start: tokens[first].start, end: tokens[last].end);
    }
  }
}
