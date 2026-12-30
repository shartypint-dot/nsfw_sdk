/// Video frames from the platform decoders of Android, iOS and macOS.
library;

import 'package:flutter/services.dart';
import 'package:nsfw_sdk_video/nsfw_sdk_video.dart';

export 'package:nsfw_sdk_video/nsfw_sdk_video.dart';

const _channel = MethodChannel('nsfw_sdk_video');

/// Opens a video file. Pass it to [VideoGuard] as `open`. Frames are scaled so
/// that neither side is longer than [maxSide].
Future<VideoSource> openVideo(String path, {int maxSide = 512}) async {
  final info = await _channel.invokeMapMethod<String, Object?>('open', {
    'path': path,
  });
  return _ChannelVideoSource(
    info!['id']! as int,
    Duration(milliseconds: info['durationMs']! as int),
    maxSide,
  );
}

final class _ChannelVideoSource implements VideoSource {
  _ChannelVideoSource(this._id, this.duration, this._maxSide);

  final int _id;
  final int _maxSide;

  @override
  final Duration duration;

  @override
  Future<VideoFrame> frameAt(Duration time) async {
    final frame = await _channel.invokeMapMethod<String, Object?>('frame', {
      'id': _id,
      'timeMs': time.inMilliseconds,
      'maxSide': _maxSide,
    });
    return VideoFrame(
      frame!['rgba']! as Uint8List,
      frame['width']! as int,
      frame['height']! as int,
      Duration(milliseconds: frame['timeMs']! as int),
    );
  }

  @override
  Future<void> close() => _channel.invokeMethod<void>('close', {'id': _id});
}
