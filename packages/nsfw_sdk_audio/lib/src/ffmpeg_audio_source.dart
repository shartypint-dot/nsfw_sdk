import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'audio_source.dart';

/// FFmpeg is missing or could not read the file.
final class FfmpegAudioException implements Exception {
  /// Creates an exception. [message] must not contain user content.
  FfmpegAudioException(this.message);

  /// What went wrong.
  final String message;

  @override
  String toString() => 'FfmpegAudioException: $message';
}

// Only local files: a playlist inside a file must not reach the network.
const _protocols = ['-protocol_whitelist', 'file,pipe'];

/// Opens the first sound track of a local audio or video file with the
/// `ffmpeg` and `ffprobe` programs.
///
/// They are not part of this package: they must be installed, or be given by
/// path. An app that ships them must follow their license (LGPL or GPL,
/// depending on the build).
Future<AudioSource> openFfmpegAudio(
  String path, {
  String ffmpeg = 'ffmpeg',
  String ffprobe = 'ffprobe',
  Duration timeout = const Duration(seconds: 60),
}) async {
  if (!File(path).existsSync()) throw FfmpegAudioException('no such file');
  final input = 'file:${File(path).absolute.path}';
  final output = await _run(
    ffprobe,
    [
      '-v', 'error', ..._protocols, //
      '-select_streams', 'a:0',
      '-show_entries', 'stream=duration:format=duration',
      '-of', 'json',
      '-i', input,
    ],
    limit: 1 << 20,
    timeout: timeout,
  );
  final Object? info = jsonDecode(utf8.decode(output, allowMalformed: true));
  if (info case {'streams': [final Map<String, Object?> stream, ...]}) {
    final format = info['format'];
    final seconds = double.tryParse('${stream['duration']}') ??
        double.tryParse('${format is Map ? format['duration'] : null}');
    if (seconds != null && seconds.isFinite && seconds > 0) {
      return _FfmpegAudio(
        ffmpeg,
        input,
        Duration(microseconds: (seconds * 1000000).round()),
        timeout,
      );
    }
    throw FfmpegAudioException('the sound has no known length');
  }
  throw const NoSoundException();
}

final class _FfmpegAudio implements AudioSource {
  _FfmpegAudio(this._ffmpeg, this._input, this.duration, this._timeout);

  final String _ffmpeg;
  final String _input;
  final Duration _timeout;

  @override
  final Duration duration;

  @override
  Future<Float32List> read(Duration start, Duration length) async {
    String seconds(Duration d) => (d.inMicroseconds / 1000000).toString();
    final most = (length.inMicroseconds * audioSampleRate ~/ 1000000) + 1;
    final bytes = await _run(
      _ffmpeg,
      [
        '-v', 'error', '-nostdin', ..._protocols, //
        '-ss', seconds(start), '-t', seconds(length),
        '-i', _input,
        '-map', 'a:0', '-ac', '1', '-ar', '$audioSampleRate',
        '-f', 's16le', 'pipe:1',
      ],
      limit: most * 2 + audioSampleRate,
      timeout: _timeout,
    );
    final data = ByteData.sublistView(bytes);
    final samples = Float32List(bytes.length ~/ 2);
    for (var i = 0; i < samples.length; i++) {
      samples[i] = data.getInt16(i * 2, Endian.little) / 32768;
    }
    return samples;
  }

  @override
  Future<void> close() async {}
}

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
    throw FfmpegAudioException('$program could not be started');
  }
  unawaited(process.stderr.drain<void>().catchError((_) {}));
  final output = BytesBuilder(copy: false);
  var tooBig = false;
  final timer = Timer(timeout, () => process.kill(ProcessSignal.sigkill));
  try {
    await for (final part in process.stdout) {
      output.add(part);
      if (output.length > limit) {
        tooBig = true;
        process.kill(ProcessSignal.sigkill);
        break;
      }
    }
    final code = await process.exitCode;
    if (code != 0 || tooBig) {
      throw FfmpegAudioException('$program could not read the file');
    }
    return output.takeBytes();
  } finally {
    timer.cancel();
  }
}
