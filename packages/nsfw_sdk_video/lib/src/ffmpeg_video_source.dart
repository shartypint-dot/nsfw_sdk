import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'video_source.dart';

/// FFmpeg is missing or could not read the video.
final class FfmpegException implements Exception {
  /// Creates an exception. [message] must not contain user content.
  FfmpegException(this.message);

  /// What went wrong.
  final String message;

  @override
  String toString() => 'FfmpegException: $message';
}

// Only local files: a playlist inside a file must not reach the network.
const _protocols = ['-protocol_whitelist', 'file,pipe'];

/// Opens a local video file with the `ffmpeg` and `ffprobe` programs.
///
/// They are not part of this package: they must be installed, or be given by
/// path. An app that ships them must follow their license (LGPL or GPL,
/// depending on the build).
///
/// ```dart
/// VideoGuard(images: imageGuard, open: openFfmpegVideo);
/// ```
Future<VideoSource> openFfmpegVideo(
  String path, {
  int maxSide = 512,
  String ffmpeg = 'ffmpeg',
  String ffprobe = 'ffprobe',
  Duration timeout = const Duration(seconds: 20),
}) async {
  if (maxSide < 1) throw ArgumentError.value(maxSide, 'maxSide');
  if (!File(path).existsSync()) throw FfmpegException('no such file');
  final input = 'file:${File(path).absolute.path}';

  final output = await _run(
    ffprobe,
    [
      '-v', 'error', ..._protocols, //
      '-select_streams', 'v:0',
      '-show_entries',
      'stream=width,height,duration:format=duration:stream_side_data=rotation',
      '-of', 'json',
      '-i', input,
    ],
    limit: 1 << 20,
    timeout: timeout,
  );
  final Object? info = jsonDecode(utf8.decode(output, allowMalformed: true));
  if (info case {'streams': [final Map<String, Object?> stream, ...]}) {
    var width = stream['width'];
    var height = stream['height'];
    // The picture can be shorter than the sound, so its own length counts.
    final format = info['format'];
    final seconds = double.tryParse('${stream['duration']}') ??
        double.tryParse('${format is Map ? format['duration'] : null}');
    if (width is int &&
        height is int &&
        width > 0 &&
        height > 0 &&
        seconds != null &&
        seconds.isFinite &&
        seconds > 0) {
      // FFmpeg turns rotated phone videos upright.
      final sides = stream['side_data_list'];
      if (sides is List) {
        for (final side in sides) {
          final rotation = side is Map ? side['rotation'] : null;
          if (rotation is num && rotation.round().abs() % 180 == 90) {
            (width, height) = (height, width);
          }
        }
      }
      final w = width! as int;
      final h = height! as int;
      final scale = math.min(1.0, maxSide / math.max(w, h));
      return _FfmpegVideoSource(
        ffmpeg,
        input,
        Duration(microseconds: (seconds * 1000000).round()),
        math.max(1, (w * scale).round()),
        math.max(1, (h * scale).round()),
        timeout,
      );
    }
  }
  throw FfmpegException('no video with a known size and length');
}

// Runs a program and returns at most [limit] bytes of its output.
Future<Uint8List> _run(
  String program,
  List<String> arguments, {
  required int limit,
  required Duration timeout,
}) async {
  final Process process;
  try {
    process = await Process.start(program, arguments);
  } on ProcessException {
    throw FfmpegException('could not start ffmpeg; is it installed?');
  }
  // Error output can name the file, so it is dropped.
  unawaited(process.stderr.drain<void>().catchError((Object _) {}));
  unawaited(process.stdin.close().catchError((Object _) {}));
  final data = BytesBuilder(copy: false);
  Future<int> collect() async {
    await for (final chunk in process.stdout) {
      data.add(chunk);
      if (data.length > limit) throw FfmpegException('too much output');
    }
    return process.exitCode;
  }

  try {
    final code = await collect().timeout(timeout);
    if (code != 0) throw FfmpegException('ffmpeg could not read the video');
    return data.takeBytes();
  } finally {
    // No effect if it has already ended.
    process.kill(ProcessSignal.sigkill);
  }
}

final class _FfmpegVideoSource implements VideoSource {
  _FfmpegVideoSource(
    this._ffmpeg,
    this._input,
    this.duration,
    this._width,
    this._height,
    this._timeout,
  );

  final String _ffmpeg;
  final String _input;
  final int _width;
  final int _height;
  final Duration _timeout;

  @override
  final Duration duration;

  @override
  Future<VideoFrame> frameAt(Duration time) async {
    final size = _width * _height * 4;
    // Close to the end there may be no later frame, for example in a video
    // with one frame per second. Then the last one before it is taken.
    final nearEnd = duration - time < const Duration(seconds: 1);
    for (final back in [
      0,
      if (nearEnd) ...[250, 500, 1000, 2000]
    ]) {
      var at = time - Duration(milliseconds: back);
      if (at.isNegative) at = Duration.zero;
      final pixels = await _run(
        _ffmpeg,
        [
          '-v', 'error', '-nostdin', ..._protocols, //
          '-ss', (at.inMicroseconds / 1000000).toStringAsFixed(6),
          '-i', _input,
          '-map', '0:v:0',
          '-frames:v', '1',
          '-vf', 'scale=$_width:$_height',
          '-f', 'rawvideo', '-pix_fmt', 'rgba',
          'pipe:1',
        ],
        limit: size,
        timeout: _timeout,
      );
      if (pixels.length == size) {
        return VideoFrame(pixels, _width, _height, time);
      }
    }
    throw FfmpegException('there is no frame at this time');
  }

  @override
  Future<void> close() async {}
}
