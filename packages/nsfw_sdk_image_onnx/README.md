# nsfw_sdk_image_onnx

ONNX Runtime runner and `SafeImage` widget for `nsfw_sdk_image`. **Not published, not yet run on a device.**

1. Make the model: `tools/image_model/convert.py` writes `image_int8.onnx` and `manifest.json`.
2. Host the file over HTTPS (or copy it to the device), then:

```dart
final model = await OnnxImageModel.load(file, sha256: pinnedSha256);
final guard = ImageGuard(model: model, preparer: prepareInBackground);

SafeImage.network(Uri.parse(url), guard: guard, placeholder: const Spinner());
```

`SafeImage` shows the placeholder while checking, the image only on `allow`, and otherwise a blurred copy
(or your `censoredBuilder`). Keep one `ImageGuard` for the app; do not create it inside `build`.

The plugin needs iOS 16 or macOS 14 at least. Web is not supported yet. The package asks for no camera or
gallery permission.

## Known build problems

- iOS and macOS: keep Swift Package Manager on. With CocoaPods, `pod install`
  fails because `download.onnxruntime.ai` has been broken since November 2026
  ([microsoft/onnxruntime#34408](https://github.com/microsoft/onnxruntime/issues/34408)).
- Android: this package cannot yet be used in the same app as
  `nsfw_sdk_audio_flutter`. Both bring their own `libonnxruntime.so`, in
  versions that do not match.
