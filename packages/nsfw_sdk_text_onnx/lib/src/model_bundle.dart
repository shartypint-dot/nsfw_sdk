import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:nsfw_sdk_core/nsfw_sdk_core.dart';

/// The folder made by the training notebook: `manifest.json`,
/// `tokenizer.json` and `model_int8.onnx`.
final class ModelBundle {
  ModelBundle._(
    this.prefix,
    this.maxLength,
    this.labels,
    this.tokenizerJson,
    this.model,
  );

  /// Reads a bundle. `manifest.json` must have the pinned SHA-256
  /// [manifestSha256], and the other files must have the hashes it lists.
  ///
  /// A bundle from a test run of the notebook is refused unless [allowSmoke].
  static Future<ModelBundle> open(
    Directory directory, {
    required String manifestSha256,
    bool allowSmoke = false,
  }) async {
    File file(String name) => File('${directory.path}/$name');
    final bytes = await file('manifest.json').readAsBytes();
    if (sha256.convert(bytes).toString() != manifestSha256.toLowerCase()) {
      throw const FormatException('manifest.json does not match its checksum');
    }
    final manifest = jsonDecode(utf8.decode(bytes)) as Map<String, Object?>;
    if (manifest['smoke'] != false && !allowSmoke) {
      throw const FormatException('this is a test model, not a trained one');
    }
    final files = manifest['files']! as Map<String, Object?>;
    for (final name in const ['model_int8.onnx', 'tokenizer.json']) {
      final expected = (files[name]! as Map<String, Object?>)['sha256'];
      final actual = await sha256.bind(file(name).openRead()).first;
      if (actual.toString() != expected) {
        throw FormatException('$name does not match the manifest');
      }
    }
    return ModelBundle._(
      manifest['prefix']! as String,
      manifest['maxLength']! as int,
      [
        for (final label in manifest['labels']! as List<Object?>)
          Category.values.byName(label! as String),
      ],
      await file('tokenizer.json').readAsString(),
      file('model_int8.onnx'),
    );
  }

  /// Put before every text.
  final String prefix;

  /// Most tokens the model reads.
  final int maxLength;

  /// Category of each model output, in order.
  final List<Category> labels;

  /// Contents of `tokenizer.json`.
  final String tokenizerJson;

  /// The ONNX file.
  final File model;
}
