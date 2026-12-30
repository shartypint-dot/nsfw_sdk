import 'package:dart_sentencepiece_tokenizer/dart_sentencepiece_tokenizer.dart';

/// Turns text into the token ids the model was trained on.
final class TextEncoder {
  /// Creates an encoder from the contents of `tokenizer.json`.
  TextEncoder(
    String tokenizerJson, {
    required this.prefix,
    required this.maxLength,
  }) : _tokenizer = HuggingFaceTokenizerLoader.fromJsonString(tokenizerJson) {
    if (maxLength < 3) {
      throw ArgumentError.value(maxLength, 'maxLength', 'too small');
    }
  }

  /// Put before every text, as during training.
  final String prefix;

  /// Most tokens the model reads.
  final int maxLength;

  final SentencePieceTokenizer _tokenizer;

  /// Ids for [text]. If there are more than [maxLength], the end is cut and
  /// the closing token kept, and `truncated` is true.
  ({List<int> ids, bool truncated}) encode(String text) {
    final ids = _tokenizer.encode('$prefix$text').ids;
    if (ids.length <= maxLength) return (ids: ids, truncated: false);
    return (ids: [...ids.take(maxLength - 1), ids.last], truncated: true);
  }
}
