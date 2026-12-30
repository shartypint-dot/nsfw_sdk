import 'dart:typed_data';

import 'package:image/image.dart' as img;

import 'resize.dart';

/// Width and height the model expects.
const int modelImageSize = 224;

/// The image could not be turned into model input.
final class ImageException implements Exception {
  /// Creates an exception. [message] must not contain user content.
  ImageException(this.message, {this.unsupported = false});

  /// What went wrong.
  final String message;

  /// True if this kind of image is not handled at all.
  final bool unsupported;

  @override
  String toString() => 'ImageException: $message';
}

/// How much work one image may cause.
final class ImageLimits {
  /// Creates limits.
  const ImageLimits({
    this.maxBytes = 20 * 1024 * 1024,
    this.maxPixels = 40 * 1000 * 1000,
    this.maxFrames = 16,
  });

  /// Largest encoded file.
  final int maxBytes;

  /// Largest number of pixels, counted over all frames of an animation.
  final int maxPixels;

  /// Most frames of an animation that are scored.
  final int maxFrames;
}

/// Model inputs made from one image.
final class PreparedImage {
  /// Creates the prepared input.
  PreparedImage(this.frames, {required this.complete});

  /// One tensor of shape 1 x 3 x 224 x 224 per scored frame.
  final List<Float32List> frames;

  /// False if some frames of an animation were left out.
  final bool complete;
}

img.Decoder _decoderFor(Uint8List b) {
  bool at(int offset, List<int> magic) {
    if (b.length < offset + magic.length) return false;
    for (var i = 0; i < magic.length; i++) {
      if (b[offset + i] != magic[i]) return false;
    }
    return true;
  }

  if (at(0, [0xff, 0xd8, 0xff])) return img.JpegDecoder();
  if (at(0, [0x89, 0x50, 0x4e, 0x47])) return img.PngDecoder();
  if (at(0, [0x47, 0x49, 0x46, 0x38])) return img.GifDecoder();
  if (at(0, [0x52, 0x49, 0x46, 0x46]) && at(8, [0x57, 0x45, 0x42, 0x50])) {
    return img.WebPDecoder();
  }
  if (at(0, [0x42, 0x4d])) return img.BmpDecoder();
  throw ImageException('unsupported image format', unsupported: true);
}

/// Decodes JPEG, PNG, GIF, WebP or BMP within [limits] and applies the EXIF
/// rotation. [complete] in the result is false if frames were skipped.
({List<img.Image> frames, bool complete}) decodeImage(
  Uint8List bytes, {
  ImageLimits limits = const ImageLimits(),
}) {
  if (bytes.length > limits.maxBytes) {
    throw ImageException('image file is too large', unsupported: true);
  }
  final decoder = _decoderFor(bytes);
  try {
    final info = decoder.startDecode(bytes);
    if (info == null || info.width <= 0 || info.height <= 0) {
      throw ImageException('the image could not be read');
    }
    // Checked before decoding, so a small file cannot claim a huge canvas.
    final pixels = info.width * info.height;
    if (pixels > limits.maxPixels) {
      throw ImageException('image has too many pixels', unsupported: true);
    }
    var complete = true;
    img.Image? image;
    if (info.numFrames > 1 && pixels * info.numFrames <= limits.maxPixels) {
      image = decoder.decode(bytes);
    } else {
      complete = info.numFrames <= 1;
      image = decoder.decode(bytes, frame: 0);
    }
    if (image == null) throw ImageException('the image could not be read');

    var frames = complete ? image.frames.toList() : [image];
    if (frames.length > limits.maxFrames) {
      // Spread over the whole animation, including the last frame.
      final last = frames.length - 1;
      final steps = limits.maxFrames > 1 ? limits.maxFrames - 1 : 1;
      frames = [
        for (var i = 0; i < limits.maxFrames; i++) frames[i * last ~/ steps],
      ];
      complete = false;
    }
    return (
      frames: [for (final f in frames) img.bakeOrientation(f)],
      complete: complete,
    );
  } on ImageException {
    rethrow;
  } catch (_) {
    throw ImageException('the image is damaged');
  }
}

/// Packed RGB bytes. Transparent areas are placed on white, as most screens
/// show them, so content cannot hide in ignored color values.
Uint8List toRgb(img.Image image) {
  final rgba = image.convert(
    format: img.Format.uint8,
    numChannels: 4,
    noAnimation: true,
  );
  final out = Uint8List(image.width * image.height * 3);
  var o = 0;
  for (final pixel in rgba) {
    final alpha = pixel.a.toInt();
    for (final value in [pixel.r, pixel.g, pixel.b]) {
      out[o++] = (value.toInt() * alpha + 255 * (255 - alpha) + 127) ~/ 255;
    }
  }
  return out;
}

/// The resized RGB bytes that the model input is made from.
Uint8List resizeForModel(img.Image image) => resizeRgb(
      toRgb(image),
      image.width,
      image.height,
      modelImageSize,
      modelImageSize,
    );

/// Channel-first floats in -1..1, from the preprocessor_config.json of the
/// model: rescale by 1/255, mean 0.5, standard deviation 0.5.
Float32List toTensor(Uint8List rgb) {
  const area = modelImageSize * modelImageSize;
  final out = Float32List(area * 3);
  for (var i = 0; i < area; i++) {
    for (var c = 0; c < 3; c++) {
      out[c * area + i] = (rgb[i * 3 + c] / 255 - 0.5) / 0.5;
    }
  }
  return out;
}

/// Model input from RGBA pixels. The alpha byte is ignored, as video frames
/// are opaque. Throws [ImageException] if the size does not fit the data.
Float32List preparePixels(Uint8List rgba, int width, int height) {
  if (width <= 0 || height <= 0 || rgba.length != width * height * 4) {
    throw ImageException('the frame size does not match its data');
  }
  final rgb = Uint8List(width * height * 3);
  for (var i = 0, o = 0; i < rgba.length; i += 4) {
    rgb[o++] = rgba[i];
    rgb[o++] = rgba[i + 1];
    rgb[o++] = rgba[i + 2];
  }
  return toTensor(
    resizeRgb(rgb, width, height, modelImageSize, modelImageSize),
  );
}

/// Decodes and preprocesses [bytes]. Throws [ImageException].
PreparedImage prepareImage(
  Uint8List bytes, {
  ImageLimits limits = const ImageLimits(),
}) {
  final decoded = decodeImage(bytes, limits: limits);
  return PreparedImage(
    [for (final f in decoded.frames) toTensor(resizeForModel(f))],
    complete: decoded.complete,
  );
}
