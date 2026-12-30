import 'dart:typed_data';

import 'package:flutter_onnxruntime/flutter_onnxruntime.dart';
import 'package:nsfw_sdk_core/nsfw_sdk_core.dart';
import 'package:nsfw_sdk_text_ml/nsfw_sdk_text_ml.dart';

import 'encoder.dart';
import 'model_bundle.dart';

/// A [TextModel] backed by ONNX Runtime. Call [close] when done.
final class OnnxTextModel implements TextModel {
  OnnxTextModel._(this._session, this._encoder, this._labels);

  /// Loads the model of [bundle].
  static Future<OnnxTextModel> load(ModelBundle bundle) async {
    final encoder = TextEncoder(
      bundle.tokenizerJson,
      prefix: bundle.prefix,
      maxLength: bundle.maxLength,
    );
    final session = await OnnxRuntime().createSession(bundle.model.path);
    return OnnxTextModel._(session, encoder, bundle.labels);
  }

  final OrtSession _session;
  final TextEncoder _encoder;
  final List<Category> _labels;

  @override
  Future<TextModelOutput> score(String text) async {
    final encoded = _encoder.encode(text);
    final length = encoded.ids.length;
    final inputs = <String, OrtValue>{};
    var outputs = <String, OrtValue>{};
    try {
      inputs['input_ids'] = await OrtValue.fromList(
        Int64List.fromList(encoded.ids),
        [1, length],
      );
      inputs['attention_mask'] = await OrtValue.fromList(
        Int64List(length)..fillRange(0, length, 1),
        [1, length],
      );
      outputs = await _session.run(inputs);
      final values = await outputs['scores']!.asFlattenedList();
      if (values.length != _labels.length) {
        throw StateError('unexpected model output');
      }
      return TextModelOutput({
        for (var i = 0; i < _labels.length; i++)
          _labels[i]: (values[i] as num).toDouble(),
      }, truncated: encoded.truncated);
    } finally {
      for (final value in [...inputs.values, ...outputs.values]) {
        await value.dispose();
      }
    }
  }

  /// Frees the native session.
  Future<void> close() => _session.close();
}
