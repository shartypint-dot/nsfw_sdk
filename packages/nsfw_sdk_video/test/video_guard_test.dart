import 'dart:async';
import 'dart:typed_data';

import 'package:nsfw_sdk_core/nsfw_sdk_core.dart';
import 'package:nsfw_sdk_image/nsfw_sdk_image.dart';
import 'package:nsfw_sdk_video/nsfw_sdk_video.dart';
import 'package:test/test.dart';

// Harmless frames are dark grey. A "marked" frame is white, and the fake
// classifier scores brightness, so no real content is needed.
const harmless = 40;
const marked = 255;

class Brightness implements ImageModel {
  var calls = 0;

  @override
  Future<double> score(Float32List pixels) async {
    calls++;
    final value = (pixels[0] + 1) / 2;
    return value > 0.9 ? 0.95 : 0.01;
  }
}

class Fake implements VideoSource {
  Fake(
    this.duration, {
    this.shade = _none,
    this.failAt = _never,
    this.delay,
    this.offset = Duration.zero,
  });

  static int _none(Duration t) => harmless;
  static bool _never(Duration t) => false;

  @override
  final Duration duration;
  final int Function(Duration) shade;
  final bool Function(Duration) failAt;
  final Duration? delay;
  final Duration offset;
  final asked = <Duration>[];
  var closed = false;

  @override
  Future<VideoFrame> frameAt(Duration time) async {
    asked.add(time);
    if (delay != null) await Future<void>.delayed(delay!);
    if (failAt(time)) throw StateError('decode');
    final rgba = Uint8List(32 * 24 * 4)..fillRange(0, 32 * 24 * 4, shade(time));
    return VideoFrame(rgba, 32, 24, time + offset);
  }

  @override
  Future<void> close() async => closed = true;
}

Duration s(num seconds) => Duration(milliseconds: (seconds * 1000).round());

/// White from [from] until [to].
int Function(Duration) between(num from, num to) =>
    (t) => t >= s(from) && t < s(to) ? marked : harmless;

void main() {
  late Brightness model;
  setUp(() => model = Brightness());

  VideoGuard guard(Fake video) => VideoGuard(
        images: ImageGuard(model: model),
        open: (_) async => video,
      );

  Future<ModerationResult> scan(
    Fake video, [
    VideoOptions options = const VideoOptions(),
  ]) =>
      guard(video).check('video', options).result;

  test('a harmless video is allowed and covered to the end', () async {
    final video = Fake(s(10));
    final session = guard(video).check('video');
    final progress = session.progress.toList();
    final result = await session.result;
    expect(result.verdict, Verdict.allow);
    expect(result.error, isNull);
    expect((await progress).last, 1);
    expect(video.asked.last, s(9.9));
    expect(video.closed, isTrue);
    // One per second, plus the frame at the end.
    expect(model.calls, 11);
  });

  test('a marked part of 2 seconds is found with its times', () async {
    final video = Fake(s(60), shade: between(30, 32));
    final session = guard(video).check('video');
    final streamed = session.findings.toList();
    final result = await session.result;
    expect(result.verdict, Verdict.block);
    expect(result.error, isNull);
    final finding = result.findings.single;
    expect(finding.category, Category.sexualExplicit);
    expect(finding.score, closeTo(0.95, 1e-9));
    expect(finding.timeRange, TimeRange(s(30), s(32)));
    expect(await streamed, [isA<Finding>()]);
  });

  test('two parts stay two ranges', () async {
    final result = await scan(Fake(
      s(20),
      shade: (t) => between(3, 5)(t) == marked ? marked : between(12, 13)(t),
    ));
    expect(result.findings.map((f) => f.timeRange), [
      TimeRange(s(3), s(5)),
      TimeRange(s(12), s(13)),
    ]);
  });

  test('a new scene is checked between two intervals', () async {
    // Shown from 4.5 to 5.0 only, which a plain 1 s interval steps over.
    Fake video() => Fake(s(10), shade: between(4.5, 5));
    expect((await scan(video())).verdict, Verdict.block);
    expect(
      (await scan(video(), const VideoOptions(sceneProbe: null))).verdict,
      Verdict.allow,
    );
  });

  test('a hit at the very end is found', () async {
    final result = await scan(Fake(s(7.3), shade: between(7.1, 8)));
    expect(result.verdict, Verdict.block);
    expect(result.findings.single.timeRange!.end, s(7.3));
  });

  test('a long video is checked completely with one frame at a time', () async {
    final video = Fake(const Duration(minutes: 10), shade: between(590, 592));
    final result = await scan(video);
    expect(model.calls, greaterThanOrEqualTo(600));
    expect(result.findings.single.timeRange, TimeRange(s(590), s(592)));
  });

  group('a partial scan is never allow', () {
    void partial(ModerationResult result, Fake video) {
      expect(result.verdict, Verdict.review);
      expect(result.error, isNotNull);
      expect(video.closed, isTrue);
    }

    test('cancel', () async {
      final video = Fake(s(100), delay: s(0.01));
      final session = guard(video).check('video');
      final progress = session.progress.toList();
      Timer(s(0.05), session.cancel);
      partial(await session.result, video);
      expect((await progress).last, lessThan(1));
    });

    test('time limit', () async {
      final video = Fake(s(100), delay: s(0.01));
      partial(
        await scan(video, VideoOptions(maxProcessingTime: s(0.05))),
        video,
      );
    });

    test('a frame that hangs', () async {
      final video = Fake(s(3), delay: s(5));
      partial(await scan(video, VideoOptions(frameTimeout: s(0.01))), video);
    });

    test('a frame that cannot be decoded', () async {
      final video = Fake(s(10), failAt: (t) => t == s(4));
      partial(await scan(video), video);
      expect(video.asked.last, s(9.9));
    });

    test('a broken video stops early', () async {
      final video = Fake(s(1000), failAt: (_) => true);
      partial(await scan(video), video);
      expect(video.asked.length, 5);
    });

    test('frames at the wrong times', () async {
      final video = Fake(s(5), offset: s(2));
      partial(await scan(video), video);
    });

    test('unknown length', () async {
      final video = Fake(Duration.zero);
      partial(await scan(video), video);
    });
  });

  test('stop at the first hit reports a partial block', () async {
    final video = Fake(s(100), shade: between(2, 100));
    final result = await scan(video, const VideoOptions(stopAtFirstHit: true));
    expect(result.verdict, Verdict.block);
    expect(result.error, isNotNull);
    expect(video.asked.last, s(2));
  });

  test('a video that cannot be opened or no model gives review', () async {
    final broken = VideoGuard(
      images: ImageGuard(model: model),
      open: (_) async => throw StateError('no'),
    );
    expect((await broken.check('x').result).verdict, Verdict.review);
    final noModel = VideoGuard(
      images: ImageGuard(),
      open: (_) async => Fake(s(3)),
    );
    expect((await noModel.check('x').result).verdict, Verdict.review);
  });

  test('bad options are refused', () {
    expect(
      () => guard(Fake(s(1)))
          .check('x', const VideoOptions(interval: Duration.zero)),
      throwsArgumentError,
    );
  });
}
