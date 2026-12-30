@TestOn('vm')
library;

import 'dart:io';

import 'package:nsfw_sdk_audio/ffmpeg.dart';
import 'package:nsfw_sdk_audio/nsfw_sdk_audio.dart';
import 'package:test/test.dart';

bool get hasFfmpeg {
  try {
    return Process.runSync('ffmpeg', ['-version']).exitCode == 0;
  } on ProcessException {
    return false;
  }
}

void main() {
  late Directory dir;

  setUpAll(() => dir = Directory.systemTemp.createTempSync('nsfw_audio'));
  tearDownAll(() => dir.deleteSync(recursive: true));

  String make(String name, List<String> args) {
    final path = '${dir.path}/$name';
    final r = Process.runSync('ffmpeg', ['-v', 'error', '-y', ...args, path]);
    expect(r.exitCode, 0, reason: '${r.stderr}');
    return path;
  }

  const tone = ['-f', 'lavfi', '-i', 'sine=frequency=440:duration=3'];

  group('with real files', () {
    test('reads common formats as 16 kHz mono', () async {
      for (final name in ['a.wav', 'a.mp3', 'a.m4a', 'a.ogg', 'a.flac']) {
        final audio = await openFfmpegAudio(make(name, tone));
        expect(audio.duration.inMilliseconds, closeTo(3000, 150));
        final part = await audio.read(
            const Duration(seconds: 1), const Duration(seconds: 1));
        expect(part.length, closeTo(audioSampleRate, 800), reason: name);
        expect(part.any((s) => s.abs() > 0.05), isTrue);
      }
    });

    test('reads the sound of a video', () async {
      final audio = await openFfmpegAudio(make('v.mp4', [
        '-f', 'lavfi', '-i', 'testsrc=duration=3:size=160x120:rate=10', //
        ...tone, '-shortest',
      ]));
      expect((await audio.read(Duration.zero, audio.duration)), isNotEmpty);
    });

    test('refuses files without sound and broken files', () async {
      final silent = make('s.mp4',
          ['-f', 'lavfi', '-i', 'testsrc=duration=1:size=64x64:rate=5']);
      final broken = File('${dir.path}/b.mp3')..writeAsStringSync('not audio');
      final list = File('${dir.path}/l.m3u8')
        ..writeAsStringSync('#EXTM3U\n#EXTINF:3,\nhttp://127.0.0.1:9/a.ts\n');
      await expectLater(
          openFfmpegAudio(silent), throwsA(isA<NoSoundException>()));
      for (final path in [broken.path, list.path, 'missing.wav']) {
        await expectLater(
            openFfmpegAudio(path), throwsA(isA<FfmpegAudioException>()));
      }
      await expectLater(openFfmpegAudio(silent, ffprobe: 'no-such-program'),
          throwsA(isA<FfmpegAudioException>()));
    });
  }, skip: hasFfmpeg ? false : 'ffmpeg is not installed');
}
