/// Writes Hindi (Devanagari) text in Latin letters, the way Roman Hindi and
/// Roman Urdu are usually typed, so that the Roman word lists apply to it.
///
/// People spell these in more than one way, so several spellings are
/// returned. Other characters are kept as they are.
List<String> romanizeDevanagari(String text) {
  final results = <String>{
    for (final style in _styles)
      text.replaceAllMapped(_word, (m) => _romanizeWord(m[0]!, style)),
  };
  return results.toList();
}

/// Whether [text] has Devanagari letters.
bool hasDevanagari(String text) => _word.hasMatch(text);

final _word = RegExp('[\u0900-\u0963\u0971-\u097F]+');

final class _Style {
  const _Style({this.aa = 'a', this.ii = 'i', this.uu = 'u', this.eh = false});

  final String aa;
  final String ii;
  final String uu;
  // "behen" rather than "bahan".
  final bool eh;
}

const _styles = [
  _Style(),
  _Style(aa: 'aa', ii: 'ee', uu: 'oo'),
  _Style(eh: true),
  _Style(aa: 'aa'),
];

const _consonants = {
  'क': 'k', 'ख': 'kh', 'ग': 'g', 'घ': 'gh', 'ङ': 'n', //
  'च': 'ch', 'छ': 'chh', 'ज': 'j', 'झ': 'jh', 'ञ': 'n',
  'ट': 't', 'ठ': 'th', 'ड': 'd', 'ढ': 'dh', 'ण': 'n',
  'त': 't', 'थ': 'th', 'द': 'd', 'ध': 'dh', 'न': 'n',
  'प': 'p', 'फ': 'ph', 'ब': 'b', 'भ': 'bh', 'म': 'm',
  'य': 'y', 'र': 'r', 'ल': 'l', 'ळ': 'l', 'व': 'v',
  'श': 'sh', 'ष': 'sh', 'स': 's', 'ह': 'h',
  // Precomposed letters with a dot.
  '\u0958': 'q', '\u0959': 'kh', '\u095A': 'gh', '\u095B': 'z',
  '\u095C': 'r', '\u095D': 'rh', '\u095E': 'f', '\u095F': 'y',
};

// What a following dot (nukta) turns a letter into.
const _dotted = {
  'क': 'q', 'ख': 'kh', 'ग': 'gh', 'ज': 'z', //
  'ड': 'r', 'ढ': 'rh', 'फ': 'f',
};

const _nukta = '\u093C';
const _virama = '\u094D';

String? _vowel(String c, _Style s) => switch (c) {
      'अ' => 'a',
      'आ' || '\u093E' => s.aa,
      'इ' || '\u093F' => 'i',
      'ई' || '\u0940' => s.ii,
      'उ' || '\u0941' => 'u',
      'ऊ' || '\u0942' => s.uu,
      'ऋ' || '\u0943' => 'ri',
      'ए' || 'ऍ' || '\u0947' || '\u0945' => 'e',
      'ऐ' || '\u0948' => 'ai',
      'ओ' || 'ऑ' || '\u094B' || '\u0949' => 'o',
      'औ' || '\u094C' => 'au',
      _ => null,
    };

final class _Syllable {
  _Syllable(this.onset, this.vowel, {this.inherent = false, this.count = 1});

  String onset;
  String? vowel;
  // The unwritten "a", which Hindi often does not say.
  bool inherent;
  // Consonants in the onset.
  int count;
  String coda = '';
}

String _romanizeWord(String word, _Style style) {
  final syllables = <_Syllable>[];
  var onset = '';
  var count = 0;
  for (var i = 0; i < word.length; i++) {
    final c = word[i];
    var consonant = _consonants[c];
    if (consonant != null) {
      if (i + 1 < word.length && word[i + 1] == _nukta) {
        consonant = _dotted[c] ?? consonant;
        i++;
      } else if (c == 'फ') {
        // Usually typed "f" in Urdu words, "ph" in Sanskrit ones.
        consonant = style.ii == 'ee' ? 'ph' : 'f';
      }
      onset += consonant;
      count++;
      final next = i + 1 < word.length ? word[i + 1] : '';
      if (next == _virama) {
        i++;
        continue;
      }
      final matra = next.isEmpty ? null : _vowel(next, style);
      if (matra != null) i++;
      syllables.add(_Syllable(onset, matra ?? 'a',
          inherent: matra == null, count: count));
      onset = '';
      count = 0;
      continue;
    }
    final vowel = _vowel(c, style);
    if (vowel != null) {
      syllables.add(_Syllable(onset, vowel, count: count));
      onset = '';
      count = 0;
    } else if ((c == '\u0902' || c == '\u0901') && syllables.isNotEmpty) {
      syllables.last.coda += 'n';
    } else if (c == '\u0903' && syllables.isNotEmpty) {
      syllables.last.coda += 'h';
    }
  }
  if (onset.isNotEmpty) syllables.add(_Syllable(onset, null, count: count));

  // Drop the unwritten "a" where Hindi does not say it.
  final last = syllables.length - 1;
  if (last > 0 && syllables[last].inherent && syllables[last].coda.isEmpty) {
    syllables[last].vowel = null;
  }
  for (var i = last - 1; i > 0; i--) {
    final s = syllables[i];
    final next = syllables[i + 1];
    if (s.inherent &&
        s.coda.isEmpty &&
        s.count == 1 &&
        next.count == 1 &&
        next.vowel != null &&
        syllables[i - 1].vowel != null) {
      s.vowel = null;
    }
  }
  if (style.eh) {
    for (var i = 0; i + 1 < syllables.length; i++) {
      final s = syllables[i];
      final next = syllables[i + 1];
      if (s.inherent && s.vowel == 'a' && next.onset == 'h') {
        s.vowel = 'e';
        if (next.inherent && next.vowel == 'a') next.vowel = 'e';
      }
    }
  }
  return [
    for (final s in syllables) '${s.onset}${s.vowel ?? ''}${s.coda}',
  ].join();
}
