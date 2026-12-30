import 'dart:typed_data';

/// One decoded frame: 4 bytes per pixel in RGBA order, upright.
final class VideoFrame {
  /// Creates a frame.
  VideoFrame(this.rgba, this.width, this.height, this.time);

  /// The pixels.
  final Uint8List rgba;

  /// Width in pixels.
  final int width;

  /// Height in pixels.
  final int height;

  /// Where in the video the decoder says this frame is.
  final Duration time;
}

/// An open video that gives single frames.
abstract interface class VideoSource {
  /// Length of the video.
  Duration get duration;

  /// The frame shown at [time], not the nearest key frame. Throws if it
  /// cannot be decoded.
  Future<VideoFrame> frameAt(Duration time);

  /// Frees the decoder.
  Future<void> close();
}

/// Opens the video at a path or URL.
typedef VideoOpener = Future<VideoSource> Function(String path);
