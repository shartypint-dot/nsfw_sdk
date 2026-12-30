import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:flutter_onnxruntime/flutter_onnxruntime.dart';
import 'package:nsfw_sdk_image/nsfw_sdk_image.dart';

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
