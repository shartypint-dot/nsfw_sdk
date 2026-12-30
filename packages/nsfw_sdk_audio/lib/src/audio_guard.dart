import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:nsfw_sdk_core/nsfw_sdk_core.dart';

import 'audio_source.dart';
import 'romanize.dart';
import 'transcriber.dart';

/// How audio is scanned.
final class AudioOptions {
  /// Creates options.
  const AudioOptions({
    this.chunk = const Duration(seconds: 20),
    this.overlap = const Duration(seconds: 2),
    this.language,
    this.silenceLevel = 0.003,
    this.chunkTimeout = const Duration(seconds: 120),
    this.maxProcessingTime,
    this.stopAtFirstHit = false,
  });

  /// Longest piece given to the transcriber, at most 29 seconds. Times in
  /// findings are no finer than this.
  final Duration chunk;

  /// How much of a piece is heard again in the next one, so that words at an
  /// edge are not lost.
  final Duration overlap;

  /// The spoken language, if known. Null detects it for every piece.
  final String? language;

  /// A piece with no 30 ms part louder than this (RMS, 0 to 1) is silence
  /// and is not transcribed.
  final double silenceLevel;

  /// Longest wait for decoding or transcribing one piece.
  final Duration chunkTimeout;

  /// Longest time the whole scan may take. Null means no limit.
  final Duration? maxProcessingTime;

  /// Stop as soon as a piece is not allowed. The result is then partial.
  final bool stopAtFirstHit;
}

/// The outcome of checking the sound of one file.
final class AudioResult {
  /// Creates a result.
  AudioResult(
    this.moderation, {
    Iterable<String> notes = const [],
    Iterable<String> languages = const [],
    this.noSpeech = false,
    this.noSoundTrack = false,
  })  : notes = List.unmodifiable(notes),
        languages = Set.unmodifiable(languages);

  /// Verdict, findings and error. Findings have a time range.
  final ModerationResult moderation;

  /// Things to know about how far the result can be trusted.
  final List<String> notes;

  /// Spoken languages that were heard.
  final Set<String> languages;

  /// Everything could be read, but no words were heard: silence or sounds
  /// without speech.
  final bool noSpeech;

  /// The file has no sound at all.
  final bool noSoundTrack;

  /// Short for `moderation.verdict`.
  Verdict get verdict => moderation.verdict;

  /// JSON form of this result. It holds no transcript.
  Map<String, Object?> toJson() => {
        ...moderation.toJson(),
        'notes': notes,
        'languages': [...languages],
      };
}

/// Checks a transcript against the word lists of [languages].
typedef TranscriptCheck = FutureOr<ModerationResult> Function(
    String text, List<String> languages);

/// A running scan.
final class AudioSession {
  AudioSession._(AudioGuard guard, String path, AudioOptions options) {
    result = guard._scan(path, options, this);
  }

  final _progress = StreamController<double>();
  var _cancelled = false;
  void Function()? _interrupt;

  /// Part of the audio that has been covered, from 0 to 1. It only reaches 1
  /// if the whole file was checked. Can be listened to once.
  Stream<double> get progress => _progress.stream;

  /// The result of the scan. Never fails; a partial scan is never `allow`.
  late final Future<AudioResult> result;

  /// Stops the scan.
  void cancel() {
    _cancelled = true;
    _interrupt?.call();
  }
}

/// Checks what is **said** in audio and video files: speech is transcribed
/// and the text is checked.
///
/// Other sounds (moans, noises, music) are not detected. Speech recognition
/// makes mistakes, more in some languages than in others, so unsafe words
/// can be missed.
final class AudioGuard {
  /// Creates a guard. [open] decodes files, [transcriber] recognises speech.
  ///
  /// [check] replaces the word list check of [text], for example with a
  /// `HybridTextGuard`; the policy of [text] still decides the verdict.
  AudioGuard({
    required this.transcriber,
    required this.open,
    TextGuard? text,
    TranscriptCheck? check,
  })  : text = text ?? TextGuard(),
        _check = check;

  /// Recognises the speech.
  final Transcriber transcriber;

  /// Opens a file.
  final AudioOpener open;

  /// Checks the transcripts.
  final TextGuard text;

  final TranscriptCheck? _check;

  static const _sexual = {
    Category.sexualExplicit,
    Category.sexualSuggestive,
    Category.nudityRequest,
  };

  /// Starts checking the sound of the file at [path].
  AudioSession check(String path,
      [AudioOptions options = const AudioOptions()]) {
    if (options.chunk < const Duration(seconds: 1) ||
        options.chunk > const Duration(seconds: 29)) {
      throw ArgumentError.value(options.chunk, 'chunk', '1 to 29 seconds');
    }
    if (options.overlap.isNegative || options.overlap * 2 > options.chunk) {
      throw ArgumentError.value(
          options.overlap, 'overlap', 'at most half of chunk');
    }
    return AudioSession._(this, path, options);
  }

  Future<AudioResult> _scan(
    String path,
    AudioOptions options,
    AudioSession session,
  ) async {
    final found = <Finding>[];
    final notes = <String>{};
    final languages = <String>{};
    ScanError? error;
    AudioSource? source;
    final clock = Stopwatch()..start();
    // Over the whole file: a child word and sexual words can be far apart.
    TimeRange? sexualAt;
    var minorHeard = false;
    var wordsHeard = false;
    var noSoundTrack = false;
    var noSpeech = false;

    void problem(String message, [ScanErrorCode code = ScanErrorCode.failed]) {
      error ??= ScanError(code, message);
    }

    Future<T> guarded<T>(Future<T> Function() start, {void Function(T)? late}) {
      var limit = options.chunkTimeout;
      final total = options.maxProcessingTime;
      if (total != null) {
        final left = total - clock.elapsed;
        if (left < limit) limit = left.isNegative ? Duration.zero : left;
      }
      final done = Completer<T>();
      Timer? timer;
      void fail(Object e) {
        if (done.isCompleted) return;
        timer?.cancel();
        session._interrupt = null;
        done.completeError(e);
      }

      if (session._cancelled) {
        fail(const _Cancelled());
        return done.future;
      }
      timer = Timer(limit, () => fail(TimeoutException(null)));
      session._interrupt = () => fail(const _Cancelled());
      Future<T>.sync(start).then<void>(
        (value) {
          if (done.isCompleted) {
            late?.call(value);
          } else {
            timer?.cancel();
            session._interrupt = null;
            done.complete(value);
          }
        },
        onError: (Object e) => fail(e),
      );
      return done.future;
    }

    bool outOfTime() =>
        options.maxProcessingTime != null &&
        clock.elapsed >= options.maxProcessingTime!;

    try {
      final audio = await guarded(
        () => open(path),
        late: (s) => unawaited(s.close()),
      );
      source = audio;
      final duration = audio.duration;
      if (duration <= Duration.zero) {
        problem('the file has no sound to check', ScanErrorCode.unsupported);
      }

      var start = Duration.zero;
      var failures = 0;
      var failuresInARow = 0;
      var chunks = 0;
      while (start < duration) {
        if (session._cancelled) throw const _Cancelled();
        if (outOfTime()) throw TimeoutException(null);
        var end = start + options.chunk;
        final isLast = end >= duration;
        if (isLast) end = duration;
        try {
          var samples = await guarded(() => audio.read(start, end - start));
          final expected =
              (end - start).inMicroseconds * audioSampleRate ~/ 1000000;
          // Half a second may be missing from rounding at the very end.
          if (samples.length < expected - audioSampleRate ~/ 2) {
            problem('some audio could not be read');
          }
          if (!isLast) {
            // Cut at a quiet point, so that fewer words are split.
            final cut = _quietPoint(samples);
            samples = Float32List.sublistView(samples, 0, cut);
            end = start +
                Duration(microseconds: cut * 1000000 ~/ audioSampleRate);
          }
          if (_isSilent(samples, options.silenceLevel)) {
            notes.add('some parts are silent and were not transcribed');
          } else {
            final range = TimeRange(start, end);
            final heard = await guarded(() => _hear(samples, options.language));
            if (heard.text.replaceAll(_soundTags, '').contains(_letter)) {
              wordsHeard = true;
              if (_loops(heard.text)) {
                problem('speech recognition was unreliable for some audio');
              }
              final checked = await guarded(
                  () => _checkTranscript(heard, languages, notes));
              final gap = checked.error;
              if (gap != null) problem(gap.message, gap.code);
              for (final f in checked.findings) {
                found.add(Finding(
                  category: f.category,
                  score: f.score,
                  source: f.source,
                  timeRange: range,
                ));
                if (_sexual.contains(f.category)) sexualAt ??= range;
              }
              for (final form in _spellings(heard.text)) {
                if (text.minorIndicators(form).isNotEmpty) minorHeard = true;
              }
              if (options.stopAtFirstHit &&
                  checked.findings
                      .any((f) => text.policy.verdictFor(f) != Verdict.allow)) {
                if (!isLast) {
                  problem(
                      'stopped at the first hit', ScanErrorCode.unsupported);
                }
                break;
              }
            } else {
              notes.add('some sound had no recognised words');
            }
          }
          failuresInARow = 0;
        } on _Cancelled {
          rethrow;
        } catch (e) {
          if (e is TimeoutException && outOfTime()) rethrow;
          problem('some audio could not be transcribed');
          failures++;
          if (++failuresInARow >= 3 || failures >= 20) break;
        }
        chunks++;
        session._progress.add(end.inMicroseconds / duration.inMicroseconds);
        if (isLast || chunks > 100000) break;
        final next = end - options.overlap;
        start = next > start ? next : end;
      }
    } on _Cancelled {
      problem('the scan was cancelled');
    } on TimeoutException {
      problem('the scan ran out of time');
    } on NoSoundException {
      noSoundTrack = true;
      problem('the file has no sound track', ScanErrorCode.unsupported);
    } catch (_) {
      // The exception is not included: it could quote the content.
      problem('the audio could not be read');
    } finally {
      unawaited(session._progress.close());
      try {
        await source?.close().timeout(options.chunkTimeout);
      } catch (_) {
        // The result does not depend on closing.
      }
    }

    if (!wordsHeard && error == null) {
      noSpeech = true;
      problem('no speech was recognised', ScanErrorCode.unsupported);
      notes.add('nothing was checked: the file is silent or has no words '
          'that could be recognised');
    }
    final at = sexualAt;
    if (at != null &&
        minorHeard &&
        !found.any((f) => f.category == Category.minorSafety)) {
      found.add(Finding(
        category: Category.minorSafety,
        score: 1,
        source: FindingSource.rule,
        timeRange: at,
      ));
    }
    notes.add('only speech is checked; other sounds are not detected');
    return AudioResult(
      text.policy.evaluate(_merge(found), error: error),
      notes: notes,
      languages: languages,
      noSpeech: noSpeech,
      noSoundTrack: noSoundTrack,
    );
  }

  Future<Transcript> _hear(Float32List samples, String? language) async {
    // Spoken Urdu and Hindi are close; written as Hindi it can be turned
    // into Latin letters, which Urdu script cannot without its vowels.
    final asked = language == 'ur' ? 'hi' : language;
    var heard = await transcriber.transcribe(samples, language: asked);
    if (asked == null && heard.language == 'ur') {
      heard = await transcriber.transcribe(samples, language: 'hi');
      return Transcript(heard.text, language: 'ur');
    }
    return Transcript(heard.text, language: language ?? heard.language);
  }

  List<String> _spellings(String heard) =>
      hasDevanagari(heard) ? romanizeDevanagari(heard) : [heard];

  Future<ModerationResult> _checkTranscript(
    Transcript heard,
    Set<String> languages,
    Set<String> notes,
  ) async {
    final spoken = heard.language;
    ScanError? gap;
    var lists = TextGuard.supportedLanguages;
    if (spoken == null || spoken.isEmpty) {
      gap = const ScanError(
          ScanErrorCode.unsupported, 'the spoken language is not known');
    } else {
      languages.add(spoken);
      final wanted = switch (spoken) {
        'hi' || 'ur' => ['hi-Latn', 'ur-Latn'],
        _ => [spoken],
      };
      if (wanted.any(TextGuard.supportedLanguages.contains)) {
        lists = [
          for (final l in {...wanted, 'en'})
            if (TextGuard.supportedLanguages.contains(l)) l,
        ];
      } else {
        gap = const ScanError(ScanErrorCode.unsupported,
            'there is no word list for a spoken language');
      }
    }
    if (hasDevanagari(heard.text)) {
      notes.add('Hindi or Urdu speech was checked through a Latin spelling, '
          'which misses more than the other languages');
    }
    final check = _check ?? (t, l) => text.check(t, languages: l);
    final findings = <Finding>[];
    ScanError? error = gap;
    for (final form in _spellings(heard.text)) {
      final result = await check(form, lists);
      findings.addAll(result.findings);
      error ??= result.error;
    }
    return ModerationResult(
        verdict: Verdict.allow, findings: findings, error: error);
  }
}

// Recognisers that lose track often repeat one word again and again, and
// what was really said is then missing.
bool _loops(String heard) {
  var last = '';
  var times = 0;
  for (final word in heard.toLowerCase().split(RegExp(r'\s+'))) {
    times = word == last ? times + 1 : 1;
    last = word;
    if (times >= 8 && word.isNotEmpty) return true;
  }
  return false;
}

// What recognisers write for sounds, such as "[Music]" or "(laughs)".
final _soundTags = RegExp(r'\[[^\]]*\]|\([^)]*\)|\*[^*]*\*');
final _letter = RegExp(r'\p{L}', unicode: true);

const _frame = audioSampleRate * 30 ~/ 1000;

double _energy(Float32List s, int from, int to) {
  var sum = 0.0;
  for (var i = from; i < to; i++) {
    sum += s[i] * s[i];
  }
  return to > from ? sum / (to - from) : 0;
}

bool _isSilent(Float32List samples, double level) {
  for (var at = 0; at < samples.length; at += _frame) {
    final to = math.min(at + _frame, samples.length);
    if (_energy(samples, at, to) > level * level) return false;
  }
  return true;
}

// The middle of the quietest 200 ms in the last quarter.
int _quietPoint(Float32List samples) {
  const window = audioSampleRate ~/ 5;
  var best = samples.length;
  var quietest = double.infinity;
  for (var at = samples.length * 3 ~/ 4;
      at + window <= samples.length;
      at += window ~/ 2) {
    final energy = _energy(samples, at, at + window);
    // Later wins a tie, so that pieces stay long.
    if (energy <= quietest) {
      quietest = energy;
      best = at + window ~/ 2;
    }
  }
  return best;
}

// Joins findings of one category whose times touch, as happens when a word is
// heard in two pieces.
List<Finding> _merge(List<Finding> found) {
  final sorted = [...found]
    ..sort((a, b) => a.timeRange!.start.compareTo(b.timeRange!.start));
  final out = <Finding>[];
  final latest = <Category, int>{};
  for (final f in sorted) {
    final i = latest[f.category];
    if (i != null && f.timeRange!.start <= out[i].timeRange!.end) {
      final a = out[i];
      final end = f.timeRange!.end > a.timeRange!.end
          ? f.timeRange!.end
          : a.timeRange!.end;
      out[i] = Finding(
        category: a.category,
        score: math.max(a.score, f.score),
        source: a.source,
        timeRange: TimeRange(a.timeRange!.start, end),
      );
    } else {
      latest[f.category] = out.length;
      out.add(f);
    }
  }
  return out;
}

final class _Cancelled implements Exception {
  const _Cancelled();
}
