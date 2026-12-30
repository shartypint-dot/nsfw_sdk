import 'normalizer.dart';

/// A word as runs of equal letters, so that "seeex" can match "sex".
final class Word {
  /// Run-length encodes [token].
  factory Word(Token token) {
    final codes = <int>[];
    final counts = <int>[];
    for (final c in token.chars) {
      if (codes.isNotEmpty && codes.last == c.code) {
        counts.last++;
      } else {
        codes.add(c.code);
        counts.add(1);
      }
    }
    return Word._(String.fromCharCodes(codes), counts);
  }

  Word._(this.key, this.counts);

  /// The word with repeated letters collapsed.
  final String key;

  /// Length of each run.
  final List<int> counts;

  /// Whether this word of the text is [term]. A letter repeated three or more
  /// times may stand for fewer; otherwise the counts must be equal, so "as"
  /// never matches "ass".
  bool matches(Word term) {
    if (key != term.key) return false;
    for (var i = 0; i < counts.length; i++) {
      final mine = counts[i];
      final theirs = term.counts[i];
      if (mine >= 3 ? theirs > mine : theirs != mine) return false;
    }
    return true;
  }
}

/// Words [first] to [last] (inclusive) matched a term carrying [value].
typedef Match<T> = ({int first, int last, T value});

/// Finds single words and phrases.
final class PhraseIndex<T> {
  final _byFirst = <String, List<(List<Word>, T)>>{};

  /// Adds a term, normalized the same way as the text.
  void add(String term, T value) {
    final words = deobfuscatedTokens(fold(term)).map(Word.new).toList();
    if (words.isEmpty) return;
    _byFirst.putIfAbsent(words.first.key, () => []).add((words, value));
  }

  /// All matches in [text].
  Iterable<Match<T>> find(List<Word> text) sync* {
    for (var i = 0; i < text.length; i++) {
      for (final (words, value)
          in _byFirst[text[i].key] ?? <(List<Word>, T)>[]) {
        if (i + words.length > text.length) continue;
        var j = 0;
        while (j < words.length && text[i + j].matches(words[j])) {
          j++;
        }
        if (j == words.length) {
          yield (first: i, last: i + j - 1, value: value);
        }
      }
    }
  }
}
