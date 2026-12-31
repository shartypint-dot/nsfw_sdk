import 'category.dart';
import 'finding.dart';
import 'result.dart';

/// Languages [ExplainResult.explain] can write in.
enum ExplanationLanguage {
  /// English.
  english,

  /// Urdu written in Latin letters.
  romanUrdu,
}

/// A message about a result that can be shown to the person who sent the
/// content.
extension ExplainResult on ModerationResult {
  /// Says what was decided and why, one reason per line. It never repeats the
  /// content itself.
  String explain([ExplanationLanguage language = ExplanationLanguage.english]) {
    final urdu = language == ExplanationLanguage.romanUrdu;
    final lines = <String>[
      switch (verdict) {
        Verdict.allow => urdu
            ? 'Ijazat hai: koi masla nahi mila.'
            : 'Allowed: nothing was found.',
        Verdict.review => urdu
            ? 'Roka gaya: isay pehle check karna zaroori hai.'
            : 'Held: this needs to be checked first.',
        Verdict.block => urdu
            ? 'Block: yeh content ijazat ke qabil nahi.'
            : 'Blocked: this content is not allowed.',
      },
    ];

    // The strongest finding of each category, strongest first.
    final strongest = <Category, Finding>{};
    for (final finding in findings) {
      if (finding.category == Category.safe) continue;
      final known = strongest[finding.category];
      if (known == null || finding.score > known.score) {
        strongest[finding.category] = finding;
      }
    }
    final ordered = strongest.values.toList()
      ..sort((a, b) => b.score.compareTo(a.score));
    for (final finding in ordered) {
      final reason = _reason(finding.category, urdu);
      final score = (finding.score * 100).round();
      final detail = <String>[
        if (finding.source == FindingSource.model)
          urdu ? 'model score $score/100' : 'model score $score of 100',
        if (finding.timeRange case final time?)
          urdu
              ? '${_clock(time.start)} se ${_clock(time.end)} tak'
              : 'from ${_clock(time.start)} to ${_clock(time.end)}',
      ];
      lines.add(
        detail.isEmpty ? '- $reason' : '- $reason (${detail.join(', ')})',
      );
    }

    final problem = error;
    if (problem != null) {
      lines.add(
        urdu
            ? '- Check mukammal nahi ho saka, is liye ijazat nahi di gayi.'
            : '- The check could not be completed, so it was not allowed.',
      );
    }
    return lines.join('\n');
  }
}

String _reason(Category category, bool urdu) => switch (category) {
      Category.sexualExplicit =>
        urdu ? 'Sexual ya adult content' : 'Sexual or adult content',
      Category.sexualSuggestive => urdu
          ? 'Ishara-angez (suggestive) content'
          : 'Sexually suggestive content',
      Category.nudityRequest =>
        urdu ? 'Nudity ki farmaish' : 'A request for nudity',
      Category.profanity => urdu ? 'Gaali ya gandi zaban' : 'Abusive language',
      Category.harassment =>
        urdu ? 'Harassment ya dhamki' : 'Harassment or threats',
      Category.restricted =>
        urdu ? 'Is app mein mamnoo lafz' : 'A word this app does not allow',
      Category.minorSafety =>
        urdu ? 'Bachon ki hifazat ka khatra' : 'Possible risk to a child',
      Category.safe => urdu ? 'Mehfooz' : 'Safe',
    };

String _clock(Duration time) =>
    '${time.inMinutes}:${(time.inSeconds % 60).toString().padLeft(2, '0')}';
