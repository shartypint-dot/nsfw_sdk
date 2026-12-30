import 'dart:async';
import 'dart:typed_data';

import 'package:nsfw_sdk_audio/nsfw_sdk_audio.dart';
import 'package:nsfw_sdk_core/nsfw_sdk_core.dart';
import 'package:test/test.dart';

/// Audio made of one-second blocks. A block's loudness says which "sentence"
/// is spoken in it, so that the fake transcriber hears what the piece holds.
Float32List audio(List<int> blocks) {
  final out = Float32List(blocks.length * audioSampleRate);
  for (var b = 0; b < blocks.length; b++) {
    for (var i = 0; i < audioSampleRate; i++) {
      out[b * audioSampleRate + i] = blocks[b] * 0.01;
    }
  }
  return out;
}

class FakeTranscriber implements Transcriber {
  FakeTranscriber(this.sentences, {this.language = 'en', this.inHindi});

  final Map<int, String> sentences;
  final String? language;
  final Map<int, String>? inHindi;
  final asked = <String?>[];
  final lengths = <int>[];

  @override
  Future<Transcript> transcribe(Float32List samples, {String? language}) async {
    asked.add(language);
    lengths.add(samples.length);
    final ids = <int>{for (final s in samples) (s / 0.01).round()};
    final table = language == 'hi' && inHindi != null ? inHindi! : sentences;
    return Transcript(
      [for (final id in ids) table[id] ?? ''].join(' ').trim(),
      language: language ?? this.language,
    );
  }

  @override
  Future<void> close() async {}
}

class Broken implements Transcriber {
  @override
  Future<Transcript> transcribe(Float32List samples, {String? language}) =>
      throw StateError('secret words');

  @override
  Future<void> close() async {}
}

class Hanging implements Transcriber {
  @override
  Future<Transcript> transcribe(Float32List samples, {String? language}) =>
      Completer<Transcript>().future;

  @override
  Future<void> close() async {}
}

const clean = 1, rude = 2, child = 3, sexual = 4;
const words = {
  clean: 'the weather is nice today',
  rude: 'you are a son of a bitch',
  child: 'the schoolchildren were there',
  sexual: 'watch this porn video',
};

AudioGuard guard(Transcriber t) => AudioGuard(
    transcriber: t, open: (path) async => PcmAudioSource(_files[path]!));

final _files = <String, Float32List>{};

Future<AudioResult> scan(
  List<int> blocks, {
  Transcriber? with_,
  AudioOptions options = const AudioOptions(),
}) {
  _files['f'] = audio(blocks);
  return guard(with_ ?? FakeTranscriber(words)).check('f', options).result;
}

List<int> run(int id, int seconds) => List.filled(seconds, id);

void main() {
  test('clean speech is allowed, with a note about other sounds', () async {
    final r = await scan(run(clean, 5));
    expect(r.verdict, Verdict.allow);
    expect(r.moderation.error, isNull);
    expect(r.languages, {'en'});
    expect(r.notes.join(), contains('other sounds are not detected'));
  });

  test('unsafe words are found with their time', () async {
    final r = await scan([...run(clean, 40), rude, ...run(clean, 40)]);
    expect(r.verdict, isNot(Verdict.allow));
    final f = r.moderation.findings.first;
    expect(f.textSpan, isNull);
    expect(f.timeRange!.start, lessThanOrEqualTo(const Duration(seconds: 40)));
    expect(f.timeRange!.end, greaterThanOrEqualTo(const Duration(seconds: 41)));
    expect(f.timeRange!.end - f.timeRange!.start,
        lessThanOrEqualTo(const Duration(seconds: 40)));
  });

  test('long audio is covered in pieces that overlap', () async {
    final t = FakeTranscriber(words);
    final r = await scan(run(clean, 100), with_: t);
    expect(r.verdict, Verdict.allow);
    expect(t.lengths.length, greaterThan(5));
    expect(t.lengths.every((n) => n <= 20 * audioSampleRate), isTrue);
    final total = t.lengths.reduce((a, b) => a + b);
    // Everything once, plus the overlaps.
    expect(total, (100 + 2 * (t.lengths.length - 1)) * audioSampleRate);
  });

  test('silence is not allowed without a note', () async {
    final t = FakeTranscriber(words);
    final r = await scan(run(0, 30), with_: t);
    expect(t.asked, isEmpty);
    expect(r.verdict, Verdict.review);
    expect(r.moderation.error!.code, ScanErrorCode.unsupported);
    expect(r.notes.join(), contains('nothing was checked'));
  });

  test('sound without words is not allowed', () async {
    final r = await scan(run(clean, 5),
        with_: FakeTranscriber({clean: '[Music] (applause) ♪'}));
    expect(r.verdict, Verdict.review);
    expect(r.notes.join(), contains('no recognised words'));
  });

  test('a recogniser stuck on one word is not allowed', () async {
    final r = await scan(run(clean, 5),
        with_: FakeTranscriber({clean: List.filled(12, 'one').join(' ')}));
    expect(r.verdict, Verdict.review);
    expect(r.moderation.error!.message, contains('unreliable'));
  });

  test('a file without a sound track is told apart', () async {
    final r = await AudioGuard(
      transcriber: FakeTranscriber(words),
      open: (_) => throw const NoSoundException(),
    ).check('f').result;
    expect(r.noSoundTrack, isTrue);
    expect(r.verdict, Verdict.review);
  });

  test('silent parts are noted', () async {
    final r = await scan([...run(clean, 15), ...run(0, 40)]);
    expect(r.verdict, Verdict.allow);
    expect(r.notes.join(), contains('silent'));
  });

  test('a failing transcriber never allows and leaks nothing', () async {
    final r = await scan(run(clean, 200), with_: Broken());
    expect(r.verdict, Verdict.review);
    expect(r.moderation.error!.code, ScanErrorCode.failed);
    expect('${r.toJson()}', isNot(contains('secret')));
  });

  test('no file, no sound, hang and cancel never allow', () async {
    final missing = await AudioGuard(
      transcriber: FakeTranscriber(words),
      open: (_) => throw StateError('x'),
    ).check('f').result;
    expect(missing.verdict, Verdict.review);
    expect((await scan([])).verdict, Verdict.review);

    final slow = await scan(run(clean, 5),
        with_: Hanging(),
        options:
            const AudioOptions(maxProcessingTime: Duration(milliseconds: 100)));
    expect(slow.verdict, Verdict.review);
    expect(slow.moderation.error!.message, contains('time'));

    _files['f'] = audio(run(clean, 5));
    final session = guard(Hanging()).check('f');
    Timer(const Duration(milliseconds: 50), session.cancel);
    final cancelled = await session.result;
    expect(cancelled.verdict, Verdict.review);
    expect(cancelled.moderation.error!.message, contains('cancel'));
  });

  test('sexual words and a child word far apart block', () async {
    final r =
        await scan([...run(child, 10), ...run(clean, 60), ...run(sexual, 10)]);
    expect(r.verdict, Verdict.block);
    expect(r.moderation.findings.map((f) => f.category),
        contains(Category.minorSafety));
  });

  test('a language without a word list is not allowed', () async {
    for (final language in ['de', 'bn', null]) {
      final r = await scan(run(clean, 5),
          with_: FakeTranscriber(words, language: language));
      expect(r.verdict, Verdict.review, reason: '$language');
    }
  });

  test('Urdu is asked for again as Hindi and checked in Latin letters',
      () async {
    final t = FakeTranscriber(
      {clean: 'تم ایک حرامی ہو'},
      language: 'ur',
      inHindi: {clean: 'तुम एक हरामी हो'},
    );
    final r = await scan(run(clean, 5), with_: t);
    expect(t.asked, [null, 'hi']);
    expect(r.languages, {'ur'});
    expect(r.verdict, isNot(Verdict.allow));
    expect(r.moderation.findings, isNotEmpty);
    expect(r.notes.join(), contains('Latin spelling'));
  });

  test('clean Hindi is allowed', () async {
    final r = await scan(run(clean, 5),
        with_:
            FakeTranscriber({clean: 'आज मौसम बहुत अच्छा है'}, language: 'hi'));
    expect(r.moderation.error, isNull);
    expect(r.verdict, Verdict.allow);
  });

  test('Urdu script that was not turned into Hindi is not allowed', () async {
    final r = await scan(run(clean, 5),
        with_: FakeTranscriber({clean: 'یہ ایک عام جملہ ہے'}, language: 'ur'),
        options: const AudioOptions());
    expect(r.verdict, Verdict.review);
  });

  test('stopping at the first hit', () async {
    final t = FakeTranscriber(words);
    final r = await scan([rude, ...run(clean, 100)],
        with_: t, options: const AudioOptions(stopAtFirstHit: true));
    expect(t.lengths.length, 1);
    expect(r.verdict, isNot(Verdict.allow));
    expect(r.moderation.error!.message, contains('first hit'));
  });

  test('bad options are refused', () {
    for (final o in [
      const AudioOptions(chunk: Duration(seconds: 31)),
      const AudioOptions(chunk: Duration.zero),
      const AudioOptions(overlap: Duration(seconds: 15)),
    ]) {
      expect(() => guard(Broken()).check('f', o), throwsArgumentError);
    }
  });

  test('pieces are cut at a quiet point', () async {
    final samples = audio(run(clean, 40));
    samples.fillRange(
        17 * audioSampleRate, 17 * audioSampleRate + audioSampleRate ~/ 2, 0);
    _files['f'] = samples;
    final t = FakeTranscriber(words);
    await guard(t).check('f').result;
    expect(t.lengths.first / audioSampleRate, closeTo(17.3, 0.4));
  });
}
