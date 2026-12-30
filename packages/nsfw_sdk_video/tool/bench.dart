/// Scans a video with a stand-in model and prints time and peak memory.
///
/// dart run tool/bench.dart VIDEO
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:nsfw_sdk_image/nsfw_sdk_image.dart';
import 'package:nsfw_sdk_video/ffmpeg.dart';
import 'package:nsfw_sdk_video/nsfw_sdk_video.dart';

class Zero implements ImageModel {
  var calls = 0;

  @override
  Future<double> score(Float32List pixels) async {
    calls++;
    return 0;
  }
}

Future<void> main(List<String> args) async {
  final model = Zero();
  final clock = Stopwatch()..start();
  final session = VideoGuard(
    images: ImageGuard(model: model),
    open: openFfmpegVideo,
  ).check(args.single);
  var next = 0.25;
  session.progress.listen((p) {
    if (p >= next) {
      stdout.writeln('${(p * 100).round()}% memory '
          '${ProcessInfo.currentRss ~/ 1048576} MB');
      next += 0.25;
    }
  });
  final result = await session.result;
  stdout.writeln('${result.verdict.name} ${result.error?.message ?? ''} '
      'checked ${model.calls} frames in ${clock.elapsed.inSeconds} s, '
      'peak ${ProcessInfo.maxRss ~/ 1048576} MB');
}
