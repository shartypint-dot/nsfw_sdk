import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:flutter_onnxruntime/flutter_onnxruntime.dart';
import 'package:nsfw_sdk_image/nsfw_sdk_image.dart';
import 'package:nsfw_sdk_text_ml/io.dart';
import 'package:path_provider/path_provider.dart';

/// The model [OnnxImageModel.download] fetches: AdamCodd/vit-base-nsfw-detector
/// (Apache-2.0), converted to int8 ONNX and pinned by size and SHA-256.
final ModelFile defaultImageModel = ModelFile(
  name: 'nsfw_image_v1_int8.onnx',
  url: Uri.parse(
    'https://github.com/shartypint-dot/nsfw_sdk/releases/download/'
    'model-v1/image_int8.onnx',
  ),
  sha256: 'a315dd70a66b9a50176fab0d4f3907f7'
      'bc5430f45fd1a1ac355e73bc2400e981',
  bytes: 89805861,
);

/// An [ImageModel] backed by ONNX Runtime, for the file made by
/// `tools/image_model/convert.py`. Call [close] when done.
final class OnnxImageModel implements ImageModel {
  OnnxImageModel._(this._session);

  /// Loads [model] after checking it against the pinned [sha256] hex digest.
  static Future<OnnxImageModel> load(
    File model, {
    required String sha256,
  }) async {
    final actual = await _digest(model);
    if (actual != sha256.toLowerCase()) {
      throw StateError('the model file does not match its checksum');
    }
    return OnnxImageModel._(await OnnxRuntime().createSession(model.path));
  }

  /// Downloads [defaultImageModel] on first use (about 90 MB, over HTTPS),
  /// verifies it and loads it. Later calls work offline.
  ///
  /// Throws [ModelException] if the download or the check fails. Without a
  /// model, images and videos are not scanned: never treat that as allowed.
  ///
  /// [onProgress] reports bytes received. [directory] overrides where the file
  /// is kept (by default, the app support directory). Android release builds
  /// need the `INTERNET` permission, and sandboxed macOS apps need the
  /// `com.apple.security.network.client` entitlement.
  static Future<OnnxImageModel> download({
    void Function(int received, int total)? onProgress,
    Directory? directory,
  }) async {
    final folder = directory ??
        Directory('${(await getApplicationSupportDirectory()).path}/nsfw_sdk');
    final File file;
    try {
      // Calls made at the same time share one download.
      file = await (_pending ??= ModelStore(folder)
          .ensure(defaultImageModel, onProgress: onProgress)
          .whenComplete(() => _pending = null));
    } on IOException catch (e) {
      throw ModelException('the download failed: $e');
    } on TimeoutException {
      throw ModelException('the download timed out');
    }
    return OnnxImageModel._(await OnnxRuntime().createSession(file.path));
  }

  static Future<File>? _pending;

  static Future<String> _digest(File file) async =>
      (await crypto.sha256.bind(file.openRead()).first).toString();

  final OrtSession _session;

  @override
  Future<double> score(Float32List pixels) async {
    OrtValue? input;
    var outputs = <String, OrtValue>{};
    try {
      input = await OrtValue.fromList(
        pixels,
        [1, 3, modelImageSize, modelImageSize],
      );
      outputs = await _session.run({'pixel_values': input});
      final values = await outputs['score']!.asFlattenedList();
      if (values.length != 1) throw StateError('unexpected model output');
      return (values.single as num).toDouble();
    } finally {
      await input?.dispose();
      for (final value in outputs.values) {
        await value.dispose();
      }
    }
  }

  /// Frees the native session.
  Future<void> close() => _session.close();
}
