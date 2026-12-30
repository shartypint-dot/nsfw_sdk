import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import 'preprocess.dart';
import 'resize.dart';

/// A blurred PNG copy of an image, without its metadata. The copy is at most
/// [maxSide] wide or high. Throws [ImageException].
Uint8List blurImage(
  Uint8List bytes, {
  int maxSide = 512,
  double strength = 0.06,
  ImageLimits limits = const ImageLimits(),
}) {
  final small = _shrink(bytes, maxSide, limits);
  final radius =
      math.max(1, (math.max(small.width, small.height) * strength).round());
  return img.encodePng(img.gaussianBlur(small, radius: radius));
}

/// A pixelated PNG copy with about [blocks] blocks along the longer side.
/// Throws [ImageException].
Uint8List pixelateImage(
  Uint8List bytes, {
  int maxSide = 512,
  int blocks = 12,
  ImageLimits limits = const ImageLimits(),
}) {
  if (blocks < 1) throw ArgumentError.value(blocks, 'blocks');
  final small = _shrink(bytes, maxSide, limits);
  final size = (math.max(small.width, small.height) / blocks).ceil();
  return img.encodePng(
    img.pixelate(small, size: size, mode: img.PixelateMode.average),
  );
}

img.Image _shrink(Uint8List bytes, int maxSide, ImageLimits limits) {
  final image = decodeImage(bytes, limits: limits).frames.first;
  final scale = math.min(1.0, maxSide / math.max(image.width, image.height));
  final width = math.max(1, (image.width * scale).round());
  final height = math.max(1, (image.height * scale).round());
  // A new image has no EXIF data, so no location or camera details.
  return img.Image.fromBytes(
    width: width,
    height: height,
    bytes: resizeRgb(toRgb(image), image.width, image.height, width, height)
        .buffer,
    numChannels: 3,
  );
}
