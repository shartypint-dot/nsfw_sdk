import '../category.dart';
import '../finding.dart';
import '../policy.dart';
import '../result.dart';
import 'age.dart';
import 'combination_rule.dart';
import 'matcher.dart';
import 'normalizer.dart';
import 'word_lists.g.dart';

/// Rule-based text and prompt checking.
///
/// It finds listed words and word combinations. It does not understand meaning.
///
/// ```dart
/// final guard = TextGuard(policy: Policy.strict());
/// final result = guard.check('some text', languages: ['en', 'ur-Latn']);
/// ```
final class TextGuard {
  /// Creates a guard.
  ///
  /// [blockList] adds your own terms per category. [allowList] stops listed
  /// words or phrases from being reported; it never affects `minorSafety`.
  /// [rules] replaces the default combination rules.
  ///
  /// [restrictedWords] also reports everyday words about the body, sex,
  /// dancing, abuse and children, such as "chest", "dance" or "kids". The
  /// lists exist for English and Roman Hindi only.
  TextGuard({
    Policy? policy,
    Map<Category, List<String>> blockList = const {},
    List<String> allowList = const [],
    List<CombinationRule>? rules,
    this.restrictedWords = false,
  })  : policy = policy ?? Policy.moderate(),
        _rules = [for (final r in rules ?? defaultRules()) _Rule(r)] {
    for (final entry in blockList.entries) {
      for (final term in entry.value) {
        _custom.add(term, (entry.key, 1.0));
      }
    }
    for (final term in allowList) {
      _allowed.add(term, true);
    }
  }

  /// Every restricted word on, with [Policy.zeroTolerance].
  factory TextGuard.zeroTolerance({
    Map<Category, List<String>> blockList = const {},
    List<String> allowList = const [],
  }) =>
      TextGuard(
        policy: Policy.zeroTolerance(),
        blockList: blockList,
        allowList: allowList,
        restrictedWords: true,
      );

  /// Whether the restricted word lists are on.
  final bool restrictedWords;

  /// Texts longer than this (in UTF-16 units) are not scanned.
  static const maxLength = 100000;

  /// Languages that currently have a word list.
  static final List<String> supportedLanguages = List.unmodifiable([
    for (final entry in wordLists.entries)
      if (entry.value.keys.any(_scores.containsKey)) entry.key,
  ]);

  /// The policy that decides the verdict.
  final Policy policy;

  final List<_Rule> _rules;
  final _custom = PhraseIndex<(Category, double)>();
  final _allowed = PhraseIndex<bool>();

  static const _scores = {
    'sexualExplicit': 0.9,
    'sexualSuggestive': 0.75,
    'nudityRequest': 0.9,
    'profanity': 0.9,
    'harassment': 0.9,
  };

  static const _sexual = {
    Category.sexualExplicit,
    Category.sexualSuggestive,
    Category.nudityRequest,
  };

  static final _lists = <String, PhraseIndex<(Category, double)>>{};

  static final _restrictedLists =
      <String, PhraseIndex<(Category, double)>>{};

  static PhraseIndex<(Category, double)> _restricted(String language) =>
      _restrictedLists.putIfAbsent(language, () {
        final index = PhraseIndex<(Category, double)>();
        for (final term
            in wordLists[language]!['restricted'] ?? const <String>[]) {
          index.add(term, (Category.restricted, 1.0));
        }
        return index;
      });

  /// "18+", which the word matcher would read as the number 18.
  static final _adultsOnly = RegExp(r'(?<![0-9])18\s*\+(?!\s*[0-9])');

  /// Minor indicators of every language are always applied.
  static final _minorWords = () {
    final index = PhraseIndex<bool>();
    for (final groups in wordLists.values) {
      for (final term in groups['minorIndicator'] ?? const <String>[]) {
        index.add(term, true);
      }
    }
    return index;
  }();

  /// The built-in combination rules (English only).
  static List<CombinationRule> defaultRules() {
    final en = wordLists['en']!;
    return [
      CombinationRule(
        category: Category.nudityRequest,
        first: en['requestTerm']!,
        second: en['nudityTerm']!,
        score: 0.9,
      ),
      CombinationRule(
        category: Category.sexualExplicit,
        first: en['actionTerm']!,
        second: en['bodyTerm']!,
        maxDistance: 4,
      ),
    ];
  }

  static PhraseIndex<(Category, double)> _index(String language) =>
      _lists.putIfAbsent(language, () {
        final index = PhraseIndex<(Category, double)>();
        for (final group in wordLists[language]!.entries) {
          final score = _scores[group.key];
          if (score == null) continue;
          final category = Category.values.byName(group.key);
          for (final term in group.value) {
            index.add(term, (category, score));
          }
        }
        return index;
      });

  /// Checks [text] with the word lists of [languages] (by default all of
  /// [supportedLanguages]). Never throws.
  ///
  /// The verdict is at least `review`, with an error, if a requested language
  /// has no list or the text uses a script none of the languages covers.
  ModerationResult check(String text, {List<String>? languages}) {
    try {
      return _check(text, languages ?? supportedLanguages);
    } catch (_) {
      // The exception is not included: it could quote the text.
      return ModerationResult.failure('text check failed');
    }
  }

  ModerationResult _check(String text, List<String> languages) {
    if (text.length > maxLength) {
      return ModerationResult.failure(
        'text is longer than $maxLength characters',
        code: ScanErrorCode.unsupported,
      );
    }
    final usable = [
      for (final l in languages)
        if (supportedLanguages.contains(l)) l,
    ];
    final chars = fold(text);
    final tokens = deobfuscatedTokens(chars);
    final words = tokens.map(Word.new).toList();

    final matches = <Match<(Category, double)>>[
      for (final language in usable) ..._index(language).find(words),
      if (restrictedWords)
        for (final language in usable) ..._restricted(language).find(words),
      ..._custom.find(words),
      for (final rule in _rules) ...rule.find(words),
    ];
    final allowed = _allowed.find(words).toList();

    final best = <(Category, int, int), Finding>{};
    void report(Category category, double score, int start, int end) {
      final key = (category, start, end);
      if ((best[key]?.score ?? -1) >= score) return;
      best[key] = Finding(
        category: category,
        score: score,
        source: FindingSource.rule,
        textSpan: TextSpan(start, end),
      );
    }

    var sexual = false;
    for (final m in matches) {
      final (category, score) = m.value;
      // Recorded before the allow list, which must not lower minorSafety.
      if (_sexual.contains(category)) sexual = true;
      if (allowed.any((a) => a.first <= m.first && a.last >= m.last)) continue;
      report(category, score, tokens[m.first].start, tokens[m.last].end);
    }

    if (restrictedWords) {
      for (final m in _adultsOnly.allMatches(text)) {
        report(Category.restricted, 1, m.start, m.end);
      }
    }

    if (sexual) {
      for (final span in minorIndicators(text)) {
        report(Category.minorSafety, 1, span.start, span.end);
      }
    }

    final findings = best.values.toList()
      ..sort((a, b) => a.textSpan!.start.compareTo(b.textSpan!.start));
    return policy.evaluate(findings, error: _gap(text, chars, languages));
  }

  /// Places in [text] that point to a minor: a child or school word, or an
  /// age under 18. On their own they are not findings; together with sexual
  /// content they mean `minorSafety`.
  List<TextSpan> minorIndicators(String text) {
    final chars = fold(text);
    final tokens = deobfuscatedTokens(chars);
    final words = tokens.map(Word.new).toList();
    return [
      for (final m in _minorWords.find(words))
        TextSpan(tokens[m.first].start, tokens[m.last].end),
      for (final age in findMinorAges(plainTokens(chars)))
        TextSpan(age.start, age.end),
    ];
  }

  /// Why part of this text could not be checked, or null.
  ScanError? _gap(String text, List<Char> chars, List<String> languages) {
    ScanError unsupported(String message) =>
        ScanError(ScanErrorCode.unsupported, message);
    if (languages.isEmpty) return unsupported('no language selected');
    final missing = [
      for (final l in languages)
        if (!supportedLanguages.contains(l)) l,
    ];
    if (missing.isNotEmpty) {
      return unsupported('no word list for: ${missing.join(', ')}');
    }
    final covered = {for (final l in languages) _scriptOf[l] ?? 'latin'};
    for (final c in chars) {
      if (!_letter.hasMatch(c.text)) continue;
      final script = _scripts.entries
          .where((e) => e.value.hasMatch(c.text))
          .map((e) => e.key)
          .firstOrNull;
      if (script == null || !covered.contains(script)) {
        return unsupported('text uses a script that was not checked');
      }
    }
    // Letters used by Urdu but not by Arabic.
    if (!languages.contains('ur') && _urduOnly.hasMatch(text)) {
      return unsupported('text looks like Urdu, which was not checked');
    }
    return null;
  }

  static const _scriptOf = {
    'ar': 'arabic',
    'ur': 'arabic',
    'ru': 'cyrillic',
    'zh': 'han',
    'hi': 'devanagari',
    'bn': 'bengali',
  };

  static final _letter = RegExp(r'^\p{L}$', unicode: true);
  static final _urduOnly = RegExp('[\u0679\u0688\u0691\u06BA\u06D2\u06C1]');
  static final _scripts = {
    'latin': RegExp(r'^\p{Script=Latin}$', unicode: true),
    'cyrillic': RegExp(r'^\p{Script=Cyrillic}$', unicode: true),
    'arabic': RegExp(r'^\p{Script=Arabic}$', unicode: true),
    'devanagari': RegExp(r'^\p{Script=Devanagari}$', unicode: true),
    'bengali': RegExp(r'^\p{Script=Bengali}$', unicode: true),
    'han': RegExp(r'^\p{Script=Han}$', unicode: true),
  };
}

/// A combination rule compiled for matching.
final class _Rule {
  _Rule(this.rule) {
    for (final term in rule.first) {
      _first.add(term, true);
    }
    for (final term in rule.second) {
      _second.add(term, true);
    }
  }

  final CombinationRule rule;
  final _first = PhraseIndex<bool>();
  final _second = PhraseIndex<bool>();

  Iterable<Match<(Category, double)>> find(List<Word> words) sync* {
    final seconds = _second.find(words).toList();
    if (seconds.isEmpty) return;
    for (final a in _first.find(words)) {
      for (final b in seconds) {
        final gap = a.last < b.first ? b.first - a.last : a.first - b.last;
        if (gap < 1 || gap > rule.maxDistance) continue;
        yield (
          first: a.first < b.first ? a.first : b.first,
          last: a.last > b.last ? a.last : b.last,
          value: (rule.category, rule.score),
        );
      }
    }
  }
}
