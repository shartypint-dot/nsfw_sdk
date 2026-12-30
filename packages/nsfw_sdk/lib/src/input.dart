import 'dart:typed_data';

import 'package:nsfw_sdk_audio/nsfw_sdk_audio.dart';
import 'package:nsfw_sdk_video/nsfw_sdk_video.dart';

/// One piece of content to check with `NsfwGuard.check`.
sealed class ModerationInput {
  const ModerationInput._();

  /// Written text, such as a message or a prompt. [languages] limits the word
  /// lists; by default all are used.
  const factory ModerationInput.text(String value, {List<String>? languages}) =
      TextInput._;

  /// An encoded image (JPEG, PNG, GIF, WebP, BMP).
  const factory ModerationInput.image(Uint8List bytes) = ImageInput._;

  /// Decoded pixels, 4 bytes each in RGBA order.
  const factory ModerationInput.pixels(Uint8List rgba, int width, int height) =
      PixelInput._;

  /// An image to download. Only `https`.
  const factory ModerationInput.imageUrl(Uri url) = ImageUrlInput._;

  /// A video file: its frames and, unless [checkSound] is false, its speech.
  const factory ModerationInput.video(
    String path, {
    bool checkSound,
    VideoOptions options,
    AudioOptions soundOptions,
  }) = VideoInput._;

  /// An audio file: its speech.
  const factory ModerationInput.audio(String path, {AudioOptions options}) =
      AudioInput._;
}

/// See [ModerationInput.text].
final class TextInput extends ModerationInput {
  const TextInput._(this.value, {this.languages}) : super._();

  /// The text.
  final String value;

  /// Word lists to use.
  final List<String>? languages;
}

/// See [ModerationInput.image].
final class ImageInput extends ModerationInput {
  const ImageInput._(this.bytes) : super._();

  /// The encoded image.
  final Uint8List bytes;
}

/// See [ModerationInput.pixels].
final class PixelInput extends ModerationInput {
  const PixelInput._(this.rgba, this.width, this.height) : super._();

  /// The pixels.
  final Uint8List rgba;

  /// Width in pixels.
  final int width;

  /// Height in pixels.
  final int height;
}

/// See [ModerationInput.imageUrl].
final class ImageUrlInput extends ModerationInput {
  const ImageUrlInput._(this.url) : super._();

  /// Where the image is.
  final Uri url;
}

/// See [ModerationInput.video].
final class VideoInput extends ModerationInput {
  const VideoInput._(
    this.path, {
    this.checkSound = true,
    this.options = const VideoOptions(),
    this.soundOptions = const AudioOptions(),
  }) : super._();

  /// The file.
  final String path;

  /// Whether the speech is checked too.
  final bool checkSound;

  /// How the frames are scanned.
  final VideoOptions options;

  /// How the speech is scanned.
  final AudioOptions soundOptions;
}

/// See [ModerationInput.audio].
final class AudioInput extends ModerationInput {
  const AudioInput._(this.path, {this.options = const AudioOptions()})
      : super._();

  /// The file.
  final String path;

  /// How the speech is scanned.
  final AudioOptions options;
}
