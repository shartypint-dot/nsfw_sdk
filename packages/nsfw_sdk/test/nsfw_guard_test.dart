import 'dart:async';
import 'dart:typed_data';

import 'package:nsfw_sdk/nsfw_sdk.dart';
import 'package:test/test.dart';

class Images implements ImageModel {
  Images(this.value);
  final double value;
  @override
  Future<double> score(Float32List pixels) async => value;
}

class Words implements Transcriber {
  Words(this.said);
  final String said;
  @override
  Future<Transcript> transcribe(Float32List samples,
          {String? language}) async =>
      Transcript(said, language: 'en');
  @override
  Future<void> close() async {}
}

class Video implements VideoSource {
  @override
  Duration get duration => const Duration(seconds: 3);
  @override
  Future<VideoFrame> frameAt(Duration time) async =>
      VideoFrame(Uint8List(8 * 8 * 4), 8, 8, time);
  @override
  Future<void> close() async {}
}

final loud = Float32List.fromList(List.filled(3 * audioSampleRate, 0.1));
final quiet = Float32List(3 * audioSampleRate);

NsfwGuard guard({
  double image = 0,
  String said = 'good morning everyone',
  Float32List? sound,
  AudioOpener? openAudio,
}) =>
    NsfwGuard(
      images: ImageSupport(Images(image)),
      video: VideoSupport((_) async => Video()),
      speech: SpeechSupport(
        Words(said),
        openAudio ?? (_) async => PcmAudioSource(sound ?? loud),
      ),
    );

const video = ModerationInput.video('v.mp4');

void main() {
  test('text works with no engines', () async {
    final report = await NsfwGuard(policy: Policy.strict())
        .check(const ModerationInput.text('good morning'));
    expect(report.verdict, Verdict.allow);
    expect(report.notes.single, contains('word rules only'));
    final rude = await NsfwGuard()
        .check(const ModerationInput.text('you son of a bitch'));
    expect(rude.verdict, isNot(Verdict.allow));
    expect(rude.toJson().toString(), isNot(contains('bitch')));
  });

  test('without engines nothing else is allowed', () async {
    final bare = NsfwGuard();
    for (final input in [
      ModerationInput.image(Uint8List(4)),
      ModerationInput.pixels(Uint8List(16), 2, 2),
      video,
      const ModerationInput.video('v', checkSound: false),
      const ModerationInput.audio('a'),
    ]) {
      final report = await bare.check(input);
      expect(report.verdict, Verdict.review, reason: '${input.runtimeType}');
      expect(report.error, isNotNull);
    }
  });

  test('a clean video with clean speech is allowed', () async {
    final progress = <double>[];
    final report = await guard().check(video, onProgress: progress.add);
    expect(report.error, isNull);
    expect(report.verdict, Verdict.allow);
    expect(progress.last, 1);
    expect([...progress]..sort(), progress);
  });

  test('picture and sound findings are in one report', () async {
    final report =
        await guard(image: 0.99, said: 'you son of a bitch').check(video);
    expect(report.verdict, Verdict.block);
    expect(report.findings.map((f) => f.source).toSet(),
        {FindingSource.model, FindingSource.rule});
    expect(report.findings.every((f) => f.timeRange != null), isTrue);
  });

  test('unsafe speech alone is enough', () async {
    final report = await guard(said: 'you son of a bitch').check(video);
    expect(report.verdict, isNot(Verdict.allow));
  });

  test('a silent video or one without a sound track is noted', () async {
    final silent = await guard(sound: quiet).check(video);
    expect(silent.verdict, Verdict.allow);
    expect(silent.notes.join(), contains('no speech'));

    final none = await guard(openAudio: (_) => throw const NoSoundException())
        .check(video);
    expect(none.verdict, Verdict.allow);
    expect(none.notes.join(), contains('no sound track'));
  });

  test('broken sound is never allow', () async {
    final report =
        await guard(openAudio: (_) => throw StateError('x')).check(video);
    expect(report.verdict, Verdict.review);
  });

  test('a silent audio file is not allowed', () async {
    final report =
        await guard(sound: quiet).check(const ModerationInput.audio('a.wav'));
    expect(report.verdict, Verdict.review);
  });

  test('leaving out the sound is said in the report', () async {
    final report = await guard(said: 'you son of a bitch')
        .check(const ModerationInput.video('v', checkSound: false));
    expect(report.verdict, Verdict.allow);
    expect(report.notes.single, contains('not checked, as asked'));
  });

  test('cancel stops a video check', () async {
    final slow = NsfwGuard(
      images: ImageSupport(Images(0)),
      video: VideoSupport((_) => Completer<VideoSource>().future),
      speech: SpeechSupport(Words(''), (_) async => PcmAudioSource(loud)),
    );
    final report = await slow.check(video,
        cancel: Future<void>.delayed(const Duration(milliseconds: 50)));
    expect(report.verdict, Verdict.review);
    expect(report.error!.message, contains('cancel'));
  });
}
