import 'category.dart';
import 'json.dart';

/// A range in the original text: [start] inclusive, [end] exclusive,
/// counted in UTF-16 code units like [String.substring].
final class TextSpan {
  /// Creates a span. Throws [ArgumentError] if the range is invalid.
  TextSpan(this.start, this.end) {
    if (start < 0 || end < start) {
      throw ArgumentError('Invalid text span $start..$end');
    }
  }

  /// Reads a span written by [toJson].
  factory TextSpan.fromJson(Map<String, Object?> json) =>
      TextSpan(read<int>(json, 'start'), read<int>(json, 'end'));

  /// First code unit of the span.
  final int start;

  /// Code unit after the last one of the span.
  final int end;

  /// JSON form of this span.
  Map<String, Object?> toJson() => {'start': start, 'end': end};

  @override
  bool operator ==(Object other) =>
      other is TextSpan && other.start == start && other.end == end;

  @override
  int get hashCode => Object.hash(start, end);
}

/// A time range in a video or audio file.
final class TimeRange {
  /// Creates a range. Throws [ArgumentError] if the range is invalid.
  TimeRange(this.start, this.end) {
    if (start.isNegative || end < start) {
      throw ArgumentError('Invalid time range $start..$end');
    }
  }

  /// Reads a range written by [toJson].
  factory TimeRange.fromJson(Map<String, Object?> json) => TimeRange(
        Duration(milliseconds: read<int>(json, 'startMs')),
        Duration(milliseconds: read<int>(json, 'endMs')),
      );

  /// Where the range begins.
  final Duration start;

  /// Where the range ends.
  final Duration end;

  /// JSON form of this range, with millisecond precision.
  Map<String, Object?> toJson() =>
      {'startMs': start.inMilliseconds, 'endMs': end.inMilliseconds};

  @override
  bool operator ==(Object other) =>
      other is TimeRange && other.start == start && other.end == end;

  @override
  int get hashCode => Object.hash(start, end);
}

/// One thing detected in the content.
///
/// A finding holds positions only, never the content itself, so it is safe
/// to store.
final class Finding {
  /// Creates a finding. Throws [ArgumentError] if [score] is outside 0..1.
  Finding({
    required this.category,
    required this.score,
    required this.source,
    this.textSpan,
    this.timeRange,
  }) {
    // Written this way so that NaN is rejected too.
    if (!(score >= 0 && score <= 1)) {
      throw ArgumentError.value(score, 'score', 'must be between 0 and 1');
    }
  }

  /// Reads a finding written by [toJson].
  factory Finding.fromJson(Map<String, Object?> json) {
    final span = read<Map<String, Object?>?>(json, 'textSpan');
    final time = read<Map<String, Object?>?>(json, 'timeRange');
    return Finding(
      category: readEnum(Category.values, json['category']),
      score: read<num>(json, 'score').toDouble(),
      source: readEnum(FindingSource.values, json['source']),
      textSpan: span == null ? null : TextSpan.fromJson(span),
      timeRange: time == null ? null : TimeRange.fromJson(time),
    );
  }

  /// What was detected.
  final Category category;

  /// Confidence from 0 to 1.
  final double score;

  /// Whether a rule or a model found it.
  final FindingSource source;

  /// Where in the text it was found, if the content was text.
  final TextSpan? textSpan;

  /// When in the media it was found, if the content was video or audio.
  final TimeRange? timeRange;

  /// JSON form of this finding.
  Map<String, Object?> toJson() => {
        'category': category.name,
        'score': score,
        'source': source.name,
        if (textSpan != null) 'textSpan': textSpan!.toJson(),
        if (timeRange != null) 'timeRange': timeRange!.toJson(),
      };
}
