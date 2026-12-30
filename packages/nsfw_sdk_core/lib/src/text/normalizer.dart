import 'fold_table.g.dart';

/// A normalized character that remembers where it came from.
final class Char {
  /// Creates a character.
  Char(this.code, this.start, this.end);

  /// Unicode code point.
  int code;

  /// Start of the source range in the original text (UTF-16 offset).
  final int start;

  /// End of the source range in the original text.
  int end;

  /// The character as a string.
  String get text => String.fromCharCode(code);
}

/// A word. Han characters are one word each.
final class Token {
  /// Creates a token from a non-empty list of characters.
  Token(this.chars);

  /// The characters of the word.
  final List<Char> chars;

  /// Start in the original text.
  int get start => chars.first.start;

  /// End in the original text.
  int get end => chars.last.end;

  /// The word.
  String get text => String.fromCharCodes([for (final c in chars) c.code]);
}

final _wordChar = RegExp(r'^[\p{L}\p{M}\p{N}]$', unicode: true);
final _han = RegExp(r'^\p{Script=Han}$', unicode: true);
final _latin = RegExp(r'^\p{Script=Latin}$', unicode: true);
final _letter = RegExp(r'^\p{L}$', unicode: true);

bool _isWord(Char c) => _wordChar.hasMatch(c.text);
bool _isLatin(Char c) => _latin.hasMatch(c.text);

bool _isInvisible(int c) =>
    c == 0xad ||
    c == 0x34f ||
    c == 0x61c ||
    c == 0x180e ||
    (c >= 0x200b && c <= 0x200f) ||
    (c >= 0x202a && c <= 0x202e) ||
    (c >= 0x2060 && c <= 0x2064) ||
    (c >= 0x2066 && c <= 0x2069) ||
    (c >= 0xfe00 && c <= 0xfe0f) ||
    c == 0xfeff ||
    (c >= 0xe0000 && c <= 0xe007f);

/// Letter variants that are typed interchangeably.
const _unify = {
  0x649: 0x64a, // alef maksura
  0x6cc: 0x64a, // Farsi/Urdu yeh
  0x6a9: 0x643, // keheh
  0x6c1: 0x647, // heh goal
  0x6be: 0x647, // heh doachashmee
  0x629: 0x647, // teh marbuta
  0x671: 0x627, // alef wasla
};

const _digitZeros = [0x660, 0x6f0, 0x966, 0x9e6];

/// Cyrillic and Greek letters that look like Latin ones.
const _lookAlikes = {
  0x430: 0x61, 0x435: 0x65, 0x43e: 0x6f, 0x440: 0x70, 0x441: 0x63, //
  0x443: 0x79, 0x445: 0x78, 0x456: 0x69, 0x455: 0x73, 0x458: 0x6a,
  0x43a: 0x6b, 0x501: 0x64, 0x261: 0x67, 0x3b1: 0x61, 0x3bf: 0x6f,
  0x3bd: 0x76, 0x3c1: 0x70, 0x3b9: 0x69, 0x3ba: 0x6b,
};

const _leet = {
  0x30: 0x6f, // 0 o
  0x31: 0x69, // 1 i
  0x33: 0x65, // 3 e
  0x34: 0x61, // 4 a
  0x35: 0x73, // 5 s
  0x37: 0x74, // 7 t
  0x40: 0x61, // @ a
  0x24: 0x73, // $ s
  0x21: 0x69, // ! i
};

const _separators = {0x20, 0x2e, 0x2d, 0x5f, 0x2a};

/// Unicode folding, invisible character removal, mark removal and digit
/// unification. Does not undo deliberate obfuscation.
List<Char> fold(String input) {
  final out = <Char>[];
  var offset = 0;
  for (final rune in input.runes) {
    final start = offset;
    offset += rune > 0xffff ? 2 : 1;
    if (_isInvisible(rune)) continue;
    final folded = foldTable[rune] ??
        String.fromCharCode(rune).toLowerCase().runes.toList();
    for (var code in folded) {
      final previous = out.isEmpty ? null : out.last;
      if (_isDroppedMark(code, previous)) {
        previous?.end = offset;
        continue;
      }
      for (final zero in _digitZeros) {
        if (code >= zero && code <= zero + 9) code = 0x30 + code - zero;
      }
      out.add(Char(_unify[code] ?? code, start, offset));
    }
  }
  _mapLookAlikes(out);
  return out;
}

bool _isDroppedMark(int c, Char? previous) {
  // Arabic vowel marks and tatweel; Devanagari and Bengali nukta.
  if ((c >= 0x610 && c <= 0x61a) ||
      (c >= 0x64b && c <= 0x65f) ||
      (c >= 0x6d6 && c <= 0x6ed) ||
      c == 0x670 ||
      c == 0x640 ||
      c == 0x93c ||
      c == 0x9bc) {
    return true;
  }
  // Accents on Latin letters, and the dots of Cyrillic "yo".
  if (c >= 0x300 && c <= 0x36f && previous != null) {
    return _isLatin(previous) || (previous.code == 0x435 && c == 0x308);
  }
  return false;
}

/// Maps look-alikes only inside words that also contain Latin letters, so
/// that real Russian or Greek text is left alone.
void _mapLookAlikes(List<Char> chars) {
  var start = 0;
  for (var i = 0; i <= chars.length; i++) {
    if (i < chars.length && _isWord(chars[i])) continue;
    final word = chars.sublist(start, i);
    if (word.any((c) => c.code >= 0x61 && c.code <= 0x7a)) {
      for (final c in word) {
        c.code = _lookAlikes[c.code] ?? c.code;
      }
    }
    start = i + 1;
  }
}

/// Splits folded text into words without undoing obfuscation.
List<Token> plainTokens(List<Char> chars) => _tokens(chars, _isWord);

List<Token> _tokens(List<Char> chars, bool Function(Char) inWord) {
  final tokens = <Token>[];
  var current = <Char>[];
  void flush() {
    if (current.isNotEmpty) tokens.add(Token(current));
    current = <Char>[];
  }

  for (final c in chars) {
    if (_han.hasMatch(c.text)) {
      flush();
      tokens.add(Token([c]));
    } else if (inWord(c)) {
      current.add(c);
    } else {
      flush();
    }
  }
  flush();
  return tokens;
}

/// Splits folded text into words, undoing leetspeak (`@` to `a`, `3` to `e`)
/// and separated letters (`s.e.x`, `s e x`).
///
/// Repeated letters are handled when matching, not here.
List<Token> deobfuscatedTokens(List<Char> chars) {
  bool symbol(Char c) => c.code == 0x40 || c.code == 0x24 || c.code == 0x21;
  final raw = _tokens(chars, (c) => _isWord(c) || symbol(c));
  // A trailing "!" is punctuation, not a letter.
  for (final token in raw) {
    while (token.chars.length > 1 && token.chars.last.code == 0x21) {
      token.chars.removeLast();
    }
  }
  final joined = _joinSeparated(raw, chars);
  for (final token in joined) {
    if (!token.chars.any((c) => _letter.hasMatch(c.text))) continue;
    for (var i = 0; i < token.chars.length; i++) {
      final c = token.chars[i];
      final mapped = _leet[c.code];
      if (mapped != null) token.chars[i] = Char(mapped, c.start, c.end);
    }
  }
  return joined;
}

/// Joins three or more single characters that share one separator.
List<Token> _joinSeparated(List<Token> tokens, List<Char> chars) {
  final position = {for (var i = 0; i < chars.length; i++) chars[i]: i};
  bool single(Token t) =>
      t.chars.length == 1 && !_han.hasMatch(t.chars.first.text);
  int? separator(Token a, Token b) {
    final i = position[a.chars.last]!;
    final j = position[b.chars.first]!;
    if (j != i + 2) return null;
    final code = chars[i + 1].code;
    return _separators.contains(code) ? code : null;
  }

  final out = <Token>[];
  var i = 0;
  while (i < tokens.length) {
    var j = i + 1;
    if (single(tokens[i])) {
      int? shared;
      while (j < tokens.length && single(tokens[j])) {
        final next = separator(tokens[j - 1], tokens[j]);
        if (next == null || (shared != null && next != shared)) break;
        shared = next;
        j++;
      }
    }
    final run = tokens.sublist(i, j);
    if (run.length >= 3 &&
        run.any((t) => _letter.hasMatch(t.chars.first.text))) {
      out.add(Token([for (final t in run) ...t.chars]));
    } else {
      out.addAll(run);
    }
    i = j;
  }
  return out;
}
