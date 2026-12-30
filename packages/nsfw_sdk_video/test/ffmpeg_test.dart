@TestOn('vm')
@Timeout(Duration(minutes: 3))
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:nsfw_sdk_core/nsfw_sdk_core.dart';
import 'package:nsfw_sdk_image/nsfw_sdk_image.dart';
import 'package:nsfw_sdk_video/ffmpeg.dart';
import 'package:nsfw_sdk_video/nsfw_sdk_video.dart';
import 'package:test/test.dart';

// Real video files made by ffmpeg: dark grey, with a white "marked" part. The
// fake classifier scores brightness, so no real content is needed.
class Brightness implements ImageModel {
  @override
  Future<double> score(Float32List pixels) async =>
      (pixels[0] + 1) / 2 > 0.9 ? 0.95 : 0.01;
}

bool _installed() {
  try {
    return Process.runSync('ffmpeg', ['-version']).exitCode == 0;
  } on ProcessException {
    return false;
  }
}

void main() {
  final skip = _installed() ? null : 'ffmpeg is not installed';
  late Directory dir;

  setUpAll(() => dir = Directory.systemTemp.createTempSync('nsfw_video'));
  tearDownAll(() => dir.deleteSync(recursive: true));

  String make(
    String name, {
    required num seconds,
    (num, num)? marked,
    int rate = 25,
    String size = '320x240',
    List<String> codec = const ['-c:v', 'mpeg4', '-q:v', '5'],
  }) {
    final path = '${dir.path}/$name';
    final box = marked == null
        ? <String>[]
        : [
            '-vf',
            'drawbox=color=white:t=fill:'
                "enable='gte(t,${marked.$1})*lt(t,${marked.$2})'",
          ];
    final result = Process.runSync('ffmpeg', [
      '-v', 'error', '-y', '-f', 'lavfi', //
      '-i', 'color=c=0x282828:s=$size:r=$rate:d=$seconds',
      ...box, ...codec, '-pix_fmt', 'yuv420p', path,
    ]);
    expect(result.exitCode, 0, reason: '${result.stderr}');
    return path;
  }

  Future<ModerationResult> scan(String path) => VideoGuard(
        images: ImageGuard(model: Brightness()),
        open: openFfmpegVideo,
      ).check(path).result;

  group('with real video files', () {
    test('a marked part of 2 seconds is found at its time', () async {
      final result = await scan(make('a b.mp4', seconds: 20, marked: (9, 11)));
      expect(result.error, isNull);
      expect(result.verdict, Verdict.block);
      expect(
        result.findings.single.timeRange,
        TimeRange(const Duration(seconds: 9), const Duration(seconds: 11)),
      );
    });

    test('other containers and codecs', () async {
      for (final (name, codec) in [
        ('b.webm', ['-c:v', 'libvpx-vp9']),
        ('b.mkv', ['-c:v', 'libx264', '-g', '250']),
        ('b.avi', ['-c:v', 'mpeg4']),
      ]) {
        final result =
            await scan(make(name, seconds: 6, marked: (3, 5), codec: codec));
        expect(result.error, isNull, reason: name);
        expect(result.verdict, Verdict.block, reason: name);
      }
    });

    test('a harmless video with one frame per second is allowed', () async {
      final result = await scan(make('slow.mp4', seconds: 4, rate: 1));
      expect(result.error, isNull);
      expect(result.verdict, Verdict.allow);
    });

    test('frames are scaled and keep their shape', () async {
      final video = await openFfmpegVideo(
        make('wide.mp4', seconds: 1, size: '1280x720'),
        maxSide: 320,
      );
      final frame = await video.frameAt(Duration.zero);
      expect((frame.width, frame.height), (320, 180));
      expect(frame.rgba.length, 320 * 180 * 4);
    });

    test('broken and missing files give review', () async {
      final text = File('${dir.path}/x.mp4')..writeAsStringSync('not a video');
      final playlist = File('${dir.path}/p.m3u8')
        ..writeAsStringSync(
          '#EXTM3U\n#EXTINF:1,\nhttps://example.com/a.ts\n#EXT-X-ENDLIST\n',
        );
      for (final path in [text.path, playlist.path, '${dir.path}/none']) {
        final result = await scan(path);
        expect(result.verdict, Verdict.review, reason: path);
        expect(result.error, isNotNull);
      }
    });

    test('a missing program gives a clear error', () async {
      final path = make('c.mp4', seconds: 1);
      expect(
        () => openFfmpegVideo(path, ffprobe: '${dir.path}/nothing'),
        throwsA(isA<FfmpegException>()),
      );
    });
  }, skip: skip);
}
