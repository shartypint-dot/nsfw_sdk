/// What kind of content a finding is about.
enum Category {
  /// Nothing of concern. Never changes a verdict.
  safe,

  /// Explicit sexual content.
  sexualExplicit,

  /// Suggestive but not explicit content.
  sexualSuggestive,

  /// A request to produce or obtain nudity.
  nudityRequest,

  /// Swearing and vulgar language.
  profanity,

  /// Insults, threats or bullying.
  harassment,

  /// A word that is harmless in many sentences but not wanted by apps that
  /// turn on restricted words.
  restricted,

  /// Possible risk to a minor. Always blocks.
  minorSafety,
}

/// The decision for a piece of content, ordered from least to most strict.
enum Verdict {
  /// No rule of the policy was triggered.
  allow,

  /// A person should look at it, or it could not be fully checked.
  review,

  /// It must not be shown or processed.
  block;

  /// The stricter of this verdict and [other].
  Verdict strictest(Verdict other) => index >= other.index ? this : other;
}

/// What produced a finding.
enum FindingSource {
  /// A deterministic rule, such as a word list.
  rule,

  /// A machine learning model.
  model,
}
