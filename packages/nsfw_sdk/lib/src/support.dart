import 'dart:typed_data';

import 'package:nsfw_sdk_audio/nsfw_sdk_audio.dart';
import 'package:nsfw_sdk_core/nsfw_sdk_core.dart';
import 'package:nsfw_sdk_image/nsfw_sdk_image.dart';
import 'package:nsfw_sdk_video/nsfw_sdk_video.dart';

// Each kind of content has its own class, so that an app which does not create
// one does not contain its code. NsfwGuard must not name the guards itself.

/// Lets an `NsfwGuard` check images.
final class ImageSupport {
  /// [preparer] and [pixelPreparer] move image work to another isolate.
  ImageSupport(
    this.model, {
    this.limits = const ImageLimits(),
    this.preparer,
    this.pixelPreparer,
  });

  /// The image classifier.
  final ImageModel model;

  /// Size limits.
  final ImageLimits limits;

  /// Decodes images.
  final Preparer? preparer;

  /// Prepares decoded pixels.
  final PixelPreparer? pixelPreparer;

  // One guard per policy, so that its limit on parallel work holds.
  final _guards = Expando<ImageGuard>();

  ImageGuard _guard(Policy policy) => _guards[policy] ??= ImageGuard(
        model: model,
        policy: policy,
        limits: limits,
        preparer: preparer,
        pixelPreparer: pixelPreparer,
      );

  /// Checks an encoded image.
  Future<ModerationResult> bytes(Uint8List bytes, Policy policy) =>
      _guard(policy).checkBytes(bytes);

  /// Checks RGBA pixels.
  Future<ModerationResult> pixels(
          Uint8List rgba, int width, int height, Policy policy) =>
      _guard(policy).checkPixels(rgba, width, height);

  /// Downloads and checks an image.
  Future<ModerationResult> url(Uri url, Policy policy) =>
      _guard(policy).checkUrl(url);
}

/// Lets an `NsfwGuard` check the frames of videos. Needs [ImageSupport] too.
final class VideoSupport {
  /// [open] decodes videos, for example `openVideo` of nsfw_sdk_video_flutter.
  VideoSupport(this.open);

  /// Opens a video.
  final VideoOpener open;

  /// Starts a scan of the frames.
  VideoSession start(
    String path,
    VideoOptions options,
    ImageSupport images,
    Policy policy,
  ) =>
      VideoGuard(images: images._guard(policy), open: open)
          .check(path, options);
}

/// Lets an `NsfwGuard` check what is said in audio and video files.
final class SpeechSupport {
  /// [transcriber] recognises speech, [open] decodes files.
  SpeechSupport(this.transcriber, this.open);

  /// Recognises the speech.
  final Transcriber transcriber;

  /// Opens a file.
  final AudioOpener open;

  /// Starts a scan of the speech.
  AudioSession start(
    String path,
    AudioOptions options,
    TextGuard text,
    TranscriptCheck? check,
  ) =>
      AudioGuard(
        transcriber: transcriber,
        open: open,
        text: text,
        check: check,
      ).check(path, options);
}
