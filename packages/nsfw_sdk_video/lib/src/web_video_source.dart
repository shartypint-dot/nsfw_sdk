import 'dart:async';
import 'dart:js_interop';
import 'dart:math' as math;

import 'package:web/web.dart' as web;

import 'video_source.dart';

/// Opens a video in the browser from a URL, including `blob:` URLs. A video
/// from another site must allow cross-origin reading, or no frame can be read.
Future<VideoSource> openWebVideo(String url, {int maxSide = 512}) async {
  final video = web.HTMLVideoElement()
    ..muted = true
    ..preload = 'auto'
    ..crossOrigin = 'anonymous';
  final ready = _next(video, video.onLoadedData);
  video.src = url;
  await ready;
  final seconds = video.duration;
  if (!seconds.isFinite || seconds <= 0 || video.videoWidth <= 0) {
    throw StateError('this video has no known length or picture');
  }
  return _WebVideoSource(video, maxSide);
}

// Completes on the next [event], or fails if the video reports an error. Both
// listeners are removed again, as this runs for every frame.
Future<void> _next(web.HTMLVideoElement video, Stream<web.Event> event) {
  final done = Completer<void>();
  final listeners = <StreamSubscription<web.Event>>[
    event.listen((_) {
      if (!done.isCompleted) done.complete();
    }),
    video.onError.listen((_) {
      if (!done.isCompleted) done.completeError(StateError('video error'));
    }),
  ];
  return done.future.timeout(const Duration(seconds: 20)).whenComplete(() {
    for (final listener in listeners) {
      unawaited(listener.cancel());
    }
  });
}

final class _WebVideoSource implements VideoSource {
  _WebVideoSource(this._video, this._maxSide);

  final web.HTMLVideoElement _video;
  final int _maxSide;
  final _canvas = web.HTMLCanvasElement();

  @override
  Duration get duration =>
      Duration(microseconds: (_video.duration * 1000000).round());

  @override
  Future<VideoFrame> frameAt(Duration time) async {
    final target = time.inMicroseconds / 1000000;
    if ((_video.currentTime - target).abs() > 0.001) {
      final seeked = _next(_video, _video.onSeeked);
      _video.currentTime = target;
      await seeked;
    }
    final scale = math.min(
      1.0,
      _maxSide / math.max(_video.videoWidth, _video.videoHeight),
    );
    final width = math.max(1, (_video.videoWidth * scale).round());
    final height = math.max(1, (_video.videoHeight * scale).round());
    _canvas
      ..width = width
      ..height = height;
    final context = _canvas.getContext('2d')! as web.CanvasRenderingContext2D;
    context.drawImage(_video, 0, 0, width, height);
    final data = context.getImageData(0, 0, width, height).data.toDart;
    return VideoFrame(
      data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      width,
      height,
      Duration(microseconds: (_video.currentTime * 1000000).round()),
    );
  }

  @override
  Future<void> close() async {
    _video
      ..removeAttribute('src')
      ..load();
  }
}
