import 'dart:isolate';
import 'dart:typed_data';

import 'package:nsfw_sdk_image/nsfw_sdk_image.dart';

/// Decodes and resizes on another isolate, so the UI stays smooth. Pass it as
/// the `preparer` of [ImageGuard].
Future<PreparedImage> prepareInBackground(
        Uint8List bytes, ImageLimits limits) =>
    Isolate.run(() => prepareImage(bytes, limits: limits));

/// The same for video frames. Pass it as the `pixelPreparer` of [ImageGuard].
Future<Float32List> preparePixelsInBackground(
  Uint8List rgba,
  int width,
  int height,
) =>
    Isolate.run(() => preparePixels(rgba, width, height));
