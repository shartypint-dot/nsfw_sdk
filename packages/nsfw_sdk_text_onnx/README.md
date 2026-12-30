# nsfw_sdk_text_onnx

Work in progress, not published. Runs the text classifier with
[flutter_onnxruntime](https://pub.dev/packages/flutter_onnxruntime).
**Not yet run on a device, and there is no trained model yet.**

```dart
// The SHA-256 of manifest.json, written into the app.
final bundle = await ModelBundle.open(
  Directory(modelFolder),
  manifestSha256: pinnedHash,
);
final model = await OnnxTextModel.load(bundle);
final guard = HybridTextGuard(model: model);
final result = await guard.check(text);
```

- Android, iOS, macOS, Windows, Linux. The plugin requires iOS 16 and macOS 14 or later.
- Not on the web: the model takes int64 inputs, which the plugin does not support there.
- This folder is outside the Dart workspace because it needs Flutter: run `flutter test` here.

## Tokenizer parity

Token ids are compared with the Python tokenizer on a test tokenizer built like the real one.
One difference is known. Python's tokenizers library drops a combining mark or joiner that sticks
to certain rewritten characters (for example after `½`); Dart keeps it, giving one extra token.
It showed up in random strings, not in the sample sentences. The effect on scores is not measured.

## Known build problems

- iOS and macOS: keep Swift Package Manager on. With CocoaPods, `pod install`
  fails because `download.onnxruntime.ai` has been broken since November 2026
  ([microsoft/onnxruntime#34408](https://github.com/microsoft/onnxruntime/issues/34408)).
- Android: this package cannot yet be used in the same app as
  `nsfw_sdk_audio_flutter`. Both bring their own `libonnxruntime.so`, in
  versions that do not match.
