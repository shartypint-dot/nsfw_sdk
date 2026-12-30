import 'package:nsfw_sdk_core/nsfw_sdk_core.dart';

/// What a classifier says about one piece of text.
final class TextModelOutput {
  /// Creates an output. Set [truncated] if the model did not see all the text.
  const TextModelOutput(this.scores, {this.truncated = false});

  /// Probability from 0 to 1 per category the model knows.
  final Map<Category, double> scores;

  /// Whether part of the text was cut off.
  final bool truncated;
}

/// A text classifier.
abstract interface class TextModel {
  /// Scores [text].
  Future<TextModelOutput> score(String text);
}
